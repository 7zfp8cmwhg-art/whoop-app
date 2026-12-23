import Foundation
import CoreBluetooth
import UIKit
import Capacitor
import CoreMotion

/* Atlas-Band: haelt die Verbindung zum WHOOP-Band nativ, auch im Hintergrund.
   Nur der Transport ist hier: verbinden, Historie abholen, quittieren, roh
   speichern. Ausgewertet wird wie bisher in der Web-App (WDayAgg ->
   wFinalizeDay). Protokoll 1:1 aus index.html (wbuildFrame, WFrameReassembler,
   wHandshake, wbuildBatchAck). Ablauf der Hintergrund-Abgleiche wie NOOP
   (BackfillPolicy, PolyForm Noncommercial, Copyright 2026 NoopApp): Abgleich
   bei Verbindung, bei Rueckkehr in die App und bei Band-Ereignissen,
   hoechstens alle 15 min; Wiederherstellung per CBCentralManager-Restore.
   Quittiert wird ein Block ERST, wenn er auf dem Speicher liegt. */

private let SVC4 = CBUUID(string: "61080001-8d6d-82b8-614a-1c8cb0f8dcc6")
private let SVC5 = CBUUID(string: "fd4b0001-cce1-4033-93ce-002d5875f58a")
private func roleUUID(_ gen: Int, _ n: Int) -> CBUUID {
    CBUUID(string: gen == 5 ? String(format: "fd4b%04x-cce1-4033-93ce-002d5875f58a", n)
                            : String(format: "6108%04x-8d6d-82b8-614a-1c8cb0f8dcc6", n))
}

// MARK: Protokoll (wie index.html)
enum WProto {
    static let SOF: UInt8 = 0xAA
    static let crc8T: [UInt8] = (0..<256).map { i -> UInt8 in
        var c = UInt8(i); for _ in 0..<8 { c = (c & 0x80) != 0 ? (c << 1) ^ 0x07 : (c << 1) }; return c }
    static let crc32T: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i); for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : (c >> 1) }; return c }
    static func crc8(_ b: [UInt8]) -> UInt8 { var c: UInt8 = 0; for x in b { c = crc8T[Int(c ^ x)] }; return c }
    static func crc32(_ b: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF; for x in b { c = crc32T[Int((c ^ UInt32(x)) & 0xFF)] ^ (c >> 8) }; return c ^ 0xFFFFFFFF }
    static func crc16(_ b: [UInt8]) -> UInt16 {
        var c: UInt16 = 0xFFFF; for x in b { c ^= UInt16(x); for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xA001 : (c >> 1) } }; return c }
    static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    static func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * UInt32($0))) & 0xFF) } }
    static let forbidden: Set<UInt8> = [0x19, 0x1D, 0x9A, 0x20, 0x24, 0x25, 0x26, 0x2D, 0x53]

    static func frame(_ inner: [UInt8], gen: Int) -> [UInt8] {
        var ip = inner; while ip.count % 4 != 0 { ip.append(0) }
        let declared = ip.count + 4, tail = le32(crc32(ip))
        if gen == 4 { let len = le16(declared); return [SOF] + len + [crc8(len)] + ip + tail }
        var head: [UInt8] = [SOF, 0x01] + le16(declared) + [0x00, 0x01]
        head += le16(Int(crc16(head)))
        return head + ip + tail
    }
    static func command(seq: UInt8, op: UInt8, payload: [UInt8], gen: Int) -> [UInt8]? {
        if forbidden.contains(op) { return nil }
        return frame([0x23, seq, op] + payload, gen: gen)
    }
    static func batchAck(seq: UInt8, token: [UInt8], gen: Int) -> [UInt8] {
        frame([0x23, seq, 0x17, 0x01] + token, gen: gen)
    }
}

/* Laengenbasiert, nie auf 0xAA resynchronisieren (Sensorwerte enthalten 0xAA). */
final class WReassembler {
    let gen: Int; var buf: [UInt8] = []; var dropped = 0
    init(gen: Int) { self.gen = gen }
    private func resync() -> Bool {
        if let i = buf.dropFirst().firstIndex(of: WProto.SOF) { buf = Array(buf[i...]); return true }
        buf = []; return false
    }
    func feed(_ chunk: [UInt8]) -> [[UInt8]] {
        buf += chunk
        var out: [[UInt8]] = []
        let hl = gen == 4 ? 4 : 8
        while buf.count >= hl + 4 {
            if buf[0] != WProto.SOF { if !resync() { break }; continue }
            let declared: Int
            if gen == 4 { declared = Int(buf[1]) | Int(buf[2]) << 8 }
            else { if buf[1] != 0x01 { if !resync() { break }; continue }; declared = Int(buf[2]) | Int(buf[3]) << 8 }
            let total = hl + declared
            if declared < 4 || total > 4096 { if !resync() { break }; continue }
            if buf.count < total { break }
            let raw = Array(buf[0..<total]); buf = Array(buf[total...])
            let headOk = gen == 4 ? raw[3] == WProto.crc8(Array(raw[1..<3]))
                                  : (Int(raw[6]) | Int(raw[7]) << 8) == Int(WProto.crc16(Array(raw[0..<6])))
            let inner = Array(raw[hl..<(total - 4)])
            let want = UInt32(raw[total-4]) | UInt32(raw[total-3]) << 8 | UInt32(raw[total-2]) << 16 | UInt32(raw[total-1]) << 24
            if headOk && WProto.crc32(inner) == want { out.append(inner) } else { dropped += 1 }
        }
        return out
    }
}

// MARK: Verbindung + Abgleich
final class AtlasBand: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = AtlasBand()
    static let restoreID = "atlas.band.central"
    var onEvent: ((String, [String: Any]) -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var ch: [Int: CBCharacteristic] = [:]          // 2 cmdTo, 3 cmdFrom, 4 events, 5 data
    private var notifyOn = 0
    private(set) var gen = 4
    /* 20.11. (erstes echtes MG): EIN gemeinsamer Puffer fuer Befehls-, Ereignis- und
       Datenkanal vermischte die Stuecke grosser Datensaetze mit Ereignis-/Konsolenpaketen
       des MG -> Pruefsumme falsch, JEDER Messsatz verworfen ("0 Messungen, 6 Bloecke").
       Jetzt ein Puffer je Kanal. */
    private var reasms: [Int: WReassembler] = [:]
    private var dropped: Int { reasms.values.reduce(0) { $0 + $1.dropped } }
    private var blockRecords = 0
    private var blockDropStart = 0, refusals: [String: Int] = [:], retryBlock = false, lastTokenSig = "", emptyBlocks = 0
    /* Zurueckholen (wearable5.0 re/REREAD_HISTORY.md, FINDINGS §17): eine Quittung loescht nichts,
       sie verschiebt nur "trim". Waehrend eines Abgleichs setzt eine Quittung mit AELTERER Seite
       trim zurueck, das Band liefert ab dort erneut. 1 Seite = Median 13,6 s Verlauf, Ring 131072
       Seiten (~20 Tage). Kein FORCE_TRIM. */
    private var recoverPages = 0
    private(set) var connected = false, ready = false, draining = false
    private var needHello = true, capped = false, scanning = false
    private var contN = 0, sameN = 0, lastSig = ""
    private var seq: UInt8 = 0, lseq: UInt8 = 0x9F
    private var lastData = Date(), drainStart = Date(), lastLink = Date.distantPast, lastRt = Date.distantPast
    private var drainRecords = 0, drainBatches = 0
    private var buf = Data()
    private var seg: FileHandle?, segURL: URL?, segBytes = 0
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var tick: Timer?
    private var liveWanted = true, liveOn = false, optical = false, r10 = false
    private var logLines: [String] = []
    // Puls einer Cardio-Aufnahme: jeder Live-Wert mit Zeit und laufender Nummer,
    // auch bei gesperrtem Bildschirm. Die Web-App holt ihn mit hrFixes({after}) ab.
    let hrBuf = AtlasSeqBuf(name: "hr.jsonl", cap: 50000)    // ~14 h bei 1 Hz
    /* Aufnahme-Flag (auch nach Neustart gueltig). Sicherheitsnetz: es gilt nur
       12 h fuer den Puls-Puffer und haelt den automatischen Abgleich hoechstens
       6 h zurueck — eine vergessene Aufnahme blockiert den Abgleich nie dauerhaft.
       Die Web-App raeumt es beim naechsten Start ohne offene Aufnahme ab. */
    private var hrSessionAge: Double { Date().timeIntervalSince1970 - ud.double(forKey: "atlasband.hrSessionAt") }
    private(set) var hrSession: Bool {
        get {
            guard ud.bool(forKey: "atlasband.hrSession") else { return false }
            if hrSessionAge > 12 * 3600 { ud.set(false, forKey: "atlasband.hrSession"); return false }
            return true
        }
        set { ud.set(newValue, forKey: "atlasband.hrSession"); if newValue { ud.set(Date().timeIntervalSince1970, forKey: "atlasband.hrSessionAt") } } }
    private var holdDrain: Bool { (hrSession && hrSessionAge <= 6 * 3600) || ecgOn }
    private var lastHr = 0, lastHrAt = Date.distantPast
    func recentHr(maxAge: Double) -> Int? { lastHr > 0 && Date().timeIntervalSince(lastHrAt) <= maxAge ? lastHr : nil }
    func hrStart(keep: Bool) {
        if !keep { hrBuf.clear() }
        hrSession = true
        setLive(true)
    }
    func hrStop() {
        let was = hrSession
        hrSession = false; hrBuf.flush()
        // Zurueckgehaltenen Abgleich nachholen (normale 15-min-Grenze gilt weiter)
        if was { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.requestDrain("event") } }
    }
    static func rtHr(_ inner: [UInt8]) -> Int? {
        var h = 0
        if inner[0] == 0x28 && inner.count >= 9 { h = Int(inner[8]) }
        else if inner[0] == 0x2B && inner.count >= 18 && inner[1] == 10 { h = Int(inner[17]) }
        else { return nil }
        return (h >= 25 && h <= 230) ? h : nil
    }
    private let ud = UserDefaults.standard

    private var deviceId: String? { get { ud.string(forKey: "atlasband.id") } set { ud.set(newValue, forKey: "atlasband.id") } }
    private var lastDrainAt: Double { get { ud.double(forKey: "atlasband.lastDrain") } set { ud.set(newValue, forKey: "atlasband.lastDrain") } }
    private var appActive: Bool { UIApplication.shared.applicationState == .active }

    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("atlasband", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var u = d; var rv = URLResourceValues(); rv.isExcludedFromBackup = true; try? u.setResourceValues(rv)
        // Lesbar nach dem ersten Entsperren — noetig fuer das Speichern im Hintergrund bei gesperrtem Handy
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: d.path)
        return d
    }()

    func start() {
        if central != nil { return }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: AtlasBand.restoreID,
                                             CBCentralManagerOptionShowPowerAlertKey: true])
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let s = self else { return }
            s.log("App im Vordergrund"); s.connectKnown(); s.requestDrain("foreground"); if s.liveWanted { s.setLive(true) }
        }
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let s = self else { return }
            s.log("App im Hintergrund"); s.flush()                                  // Live-Puls bleibt an: weckt die App, damit sie im Hintergrund abholt
            s.hrBuf.flush()
        }
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.onTick() }
        trimLog()
        log("App gestartet (\(UIApplication.shared.applicationState == .background ? "im Hintergrund, von iOS geweckt" : "vom Nutzer"))")
    }

    /* 22.11.: Protokoll auch in einer Datei. Beendet iOS die App ueber Nacht, war das Protokoll
       im Speicher weg und niemand sah, wo die Nacht haengen blieb. Die Datei bleibt (~2.000 Zeilen). */
    static let logURL = AtlasBand.dir.appendingPathComponent("log.txt")
    func log(_ m: String) {
        let f = DateFormatter(); f.dateFormat = "dd.MM. HH:mm:ss"
        let line = f.string(from: Date()) + " " + m
        logLines.append(line); if logLines.count > 200 { logLines.removeFirst(logLines.count - 200) }
        if let h = try? FileHandle(forWritingTo: AtlasBand.logURL) { h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); h.closeFile() }
        else { try? (line + "\n").data(using: .utf8)!.write(to: AtlasBand.logURL) }
        onEvent?("log", ["m": m])
    }
    func logTail(_ n: Int) -> [String] {
        guard let t = try? String(contentsOf: AtlasBand.logURL, encoding: .utf8) else { return logLines }
        let ls = t.split(separator: "\n").map(String.init); return Array(ls.suffix(n))
    }
    private func trimLog() {
        guard let t = try? String(contentsOf: AtlasBand.logURL, encoding: .utf8) else { return }
        let ls = t.split(separator: "\n"); if ls.count > 2000 { try? (ls.suffix(1500).joined(separator: "\n") + "\n").write(to: AtlasBand.logURL, atomically: true, encoding: .utf8) }
    }
    private func emitState() { onEvent?("state", status()) }

    func status() -> [String: Any] {
        ["connected": connected, "ready": ready, "draining": draining, "gen": gen,
         "deviceId": deviceId ?? "", "lastDrainAt": lastDrainAt * 1000, "drainRecords": drainRecords, "dropped": dropped,
         "segments": closedSegments().count, "live": liveOn, "log": Array(logLines.suffix(40))]
    }

    // MARK: Geraet
    func configure(id: String?) {
        if let id = id, !id.isEmpty, id != deviceId { deviceId = id; peripheral = nil }
        connectKnown()
    }
    func pair() { guard let c = central, c.state == .poweredOn else { return }
        scanning = true; c.scanForPeripherals(withServices: [SVC4, SVC5], options: nil); log("suche Band")
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let s = self, s.scanning else { return }; s.scanning = false; s.central?.stopScan(); s.log("kein Band gefunden") }
    }
    func forget() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil; deviceId = nil; connected = false; ready = false; emitState()
    }
    private func connectKnown() {
        guard let c = central, c.state == .poweredOn else { return }
        if let p = peripheral { if p.state == .disconnected { c.connect(p, options: nil) }; return }
        if let s = deviceId, let u = UUID(uuidString: s), let p = c.retrievePeripherals(withIdentifiers: [u]).first {
            adopt(p); c.connect(p, options: nil); log("verbinde (wartet, bis das Band in der Naehe ist)"); return }
        /* Automatisch, aber SICHER: nur ein Band, das iOS schon mit DIESEM iPhone
           verbunden hat (gekoppelt in den Bluetooth-Einstellungen). Nie ein
           fremdes Band in der Naehe per Suche uebernehmen. */
        if let p = c.retrieveConnectedPeripherals(withServices: [SVC4, SVC5]).first {
            deviceId = p.identifier.uuidString; adopt(p); c.connect(p, options: nil)
            log("gekoppeltes Band uebernommen: \(p.name ?? "WHOOP")")
            onEvent?("paired", ["id": p.identifier.uuidString, "name": p.name ?? "WHOOP"]); return }
        // Wie NOOP: ohne gemerktes Band (z.B. nach Neuinstallation) selbst suchen und ein WHOOP
        // in direkter Naehe uebernehmen (starkes Signal = am eigenen Handgelenk). Wiederholt sich
        // alle 2 min, bis ein Band gefunden ist.
        if deviceId == nil && !scanning { autoPair = true; pair()
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in if self?.deviceId == nil { self?.connectKnown() } } }
    }
    private var autoPair = false
    private func adopt(_ p: CBPeripheral) { peripheral = p; p.delegate = self }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("Bluetooth: \(c.state.rawValue)")
        if c.state == .poweredOn {
            if let p = peripheral, p.state == .connected { didConnectSetup(p) } else { connectKnown() }
        } else { connected = false; ready = false; emitState() }
    }
    func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        let ps = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        if let p = ps.first(where: { $0.identifier.uuidString == deviceId }) ?? ps.first {
            adopt(p); log("vom System wiederhergestellt") }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard scanning else { return }
        // automatische Suche: nur ein Band direkt am Telefon/Handgelenk (Signal staerker als -70 dBm)
        if autoPair && (rssi.intValue < -70 || rssi.intValue == 127) { return }
        autoPair = false
        scanning = false; c.stopScan(); deviceId = p.identifier.uuidString; adopt(p); c.connect(p, options: nil)
        log("Band gefunden: \(p.name ?? "WHOOP")"); onEvent?("paired", ["id": p.identifier.uuidString, "name": p.name ?? "WHOOP"])
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { log("verbunden"); didConnectSetup(p) }
    private var clockSet = false
    /* Bandeigene Uhr stellen (SET_CLOCK 0x0A, [u32 Sekunden][u32 0], wie die Web-App): nach leerem Akku
       setzt sie sich zurueck, dann tragen alle neuen Messungen falsche Zeiten und erscheinen nicht. */
    private func setClock(_ why: String) {
        guard ready else { return }
        send(0x0A, WProto.le32(UInt32(Date().timeIntervalSince1970)) + [0, 0, 0, 0]); clockSet = true; log("Banduhr gestellt (\(why))")
    }
    private func didConnectSetup(_ p: CBPeripheral) {
        clockSet = false; ecgOn = false; ecgStage = 0
        adopt(p); connected = true; ready = false; needHello = true; notifyOn = 0; ch = [:]; reasms = [:]   // halbe Pakete der alten Verbindung verwerfen
        p.discoverServices([SVC4, SVC5]); emitState()
    }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        log("Verbindung fehlgeschlagen"); c.connect(p, options: nil)
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        log("getrennt"); connected = false; ready = false; liveOn = false; ecgOn = false; ecgStage = 0
        if draining { endDrain(sendAbort: false) }
        emitState()
        if deviceId != nil { c.connect(p, options: nil) }   // wartet ohne Zeitlimit, bis das Band zurueck ist
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == SVC4 || $0.uuid == SVC5 }) else { log("kein WHOOP-Dienst"); return }
        let ng = s.uuid == SVC5 ? 5 : 4
        if ng != gen { flush(); closeSegment() }   // Bandwechsel: offenen Block der alten Generation abschliessen
        gen = ng; reasms = [:]
        p.discoverCharacteristics((2...5).map { roleUUID(gen, $0) }, for: s)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] { for n in 2...5 where c.uuid == roleUUID(gen, n) { ch[n] = c } }
        for n in [5, 3, 4] { if let c = ch[n] { p.setNotifyValue(true, for: c) } }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let e = error { log("Abo fehlgeschlagen: \(e.localizedDescription)"); return }
        notifyOn += 1
        if notifyOn >= 3 && !ready { ready = true; log("bereit (Gen \(gen))"); emitState()
            if gen == 5 { sendLive(0x6B, [1, 0]); log("MG: Roh-Aufzeichnung (optisch) aus") }
            requestDrain("connect"); if liveWanted && !draining { setLive(true) } }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let v = c.value else { return }
        let role = (2...5).first { roleUUID(gen, $0) == c.uuid } ?? 0
        handle([UInt8](v), role: role)
    }

    // MARK: Schreiben
    private func write(_ bytes: [UInt8]?) {
        guard let b = bytes, let p = peripheral, let c = ch[2], p.state == .connected else { return }
        let t: CBCharacteristicWriteType = c.properties.contains(.write) ? .withResponse : .withoutResponse
        p.writeValue(Data(b), for: c, type: t)
    }
    private func nextSeq() -> UInt8 { seq = seq &+ 1; return seq }
    private func send(_ op: UInt8, _ pl: [UInt8]) { write(WProto.command(seq: nextSeq(), op: op, payload: pl, gen: gen)) }
    /* EKG (nur MG): Ablauf nach NOOP docs/PROTOCOL_ECG.md — Handgelenk waehlen (123),
       Live-Ausgabe gefiltert an (139), Erzeugung starten (124 01 02). Stopp: 124 01 01,
       dann 139 01 00. Die Antworten (Typ 0x24) gehen als "ecgAck" an die App, die
       Messpakete (Typ 0x2B, Layout 17) als "ecg". Waehrend der Messung kein Abgleich. */
    private(set) var ecgOn = false
    private var ecgStage = 0, ecgStartedAt = Date.distantPast          // 1 = wartet auf die Handgelenk-Quittung
    func ecg(on: Bool, wrist: Int) {
        guard gen == 5, ready else { onEvent?("ecgAck", ["op": 0, "result": -1]); return }
        /* Ablauf nach NOOP docs/PROTOCOL_ECG.md: Handgelenk waehlen und QUITTUNG abwarten, dann
           Live-Ausgabe (139) an und Start (124). Kein zweiter Start, solange einer laeuft: ein
           Doppelstart kann die Begleit-Aufzeichnung (optisch/IMU) beim Stopp anlassen. */
        if on {
            if ecgOn { log("EKG laeuft schon: kein zweiter Start"); onEvent?("ecgAck", ["op": 0, "result": -3]); return }
            ecgOn = true; ecgStage = 1; let myStart = Date(); ecgStartedAt = myStart
            // Sicherheitsnetz: stoppt die Web-App nicht (gesperrt, beendet), stoppt der iOS-Teil nach 90 s selbst
            DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
                guard let s = self, s.ecgOn, s.ecgStartedAt == myStart else { return }
                s.log("EKG: Sicherheits-Stopp nach 90 s"); s.ecg(on: false, wrist: 2) }
            sendLive(123, [1, UInt8(wrist == 1 ? 1 : 2)])
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let s = self, s.ecgStage == 1 else { return }
                s.ecgStage = 0; s.ecgOn = false; s.log("EKG: Band hat das Handgelenk nicht bestaetigt")
                s.onEvent?("ecgAck", ["op": 123, "result": -2]) }
        } else {
            ecgStage = 0
            sendLive(124, [1, 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.sendLive(139, [1, 0]) }
            // Begleit-Aufzeichnung sicher aus (sonst laeuft die Roh-Aufzeichnung weiter: langsamer Abgleich)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.sendLive(0x6B, [1, 0]); self?.ecgOn = false }
        }
    }
    private func sendLive(_ op: UInt8, _ pl: [UInt8]) {
        lseq = lseq &+ 1; if lseq < 0xA0 { lseq = 0xA0 }
        write(WProto.command(seq: lseq, op: op, payload: pl, gen: gen))
    }

    // MARK: Empfang
    private func handle(_ bytes: [UInt8], role: Int) {
        let reasm = reasms[role] ?? { let r = WReassembler(gen: gen); reasms[role] = r; return r }()
        endStaleDrain()
        if draining { lastData = Date() }
        if ready && Date().timeIntervalSince(lastLink) > 10 { lastLink = Date(); sendLive(0x01, [0]) }  // LINK_VALID
        for inner in reasm.feed(bytes) {
            guard inner.count >= 1 else { continue }
            switch inner[0] {
            case 0x2F:   // Historie
                if draining { buf += WProto.le16(inner.count); buf += inner; drainRecords += 1; blockRecords += 1
                    if drainRecords % 2000 == 0 { onEvent?("progress", ["records": drainRecords]) } }
            case 0x31:   // Metadaten
                guard inner.count >= 3, draining else { break }
                if inner[2] == 2 && inner.count >= 21 && recoverPages > 0 {
                    let tok = Array(inner[13..<21])
                    var page = Int(tok[0]) | Int(tok[1]) << 8 | Int(tok[2]) << 16 | Int(tok[3]) << 24
                    var wrap = Int(tok[4]) | Int(tok[5]) << 8 | Int(tok[6]) << 16 | Int(tok[7]) << 24
                    page -= recoverPages; if page < 0 { page += 131072; wrap -= 1 }
                    recoverPages = 0; blockRecords = 0
                    if wrap < 0 { log("Zurueckholen: Ziel vor Ringbeginn, abgebrochen"); break }
                    log("Zurueckholen: Lesezeiger auf Seite \(page) (Runde \(wrap))")
                    write(WProto.batchAck(seq: nextSeq(), token: WProto.le32(UInt32(page)) + WProto.le32(UInt32(wrap)), gen: gen))
                    break
                }
                if inner[2] == 2 && inner.count >= 21 {
                    // Sicherheitsbremse: ein Block ohne einen einzigen lesbaren Messsatz wird NICHT
                    // quittiert (sonst loescht das Band Daten, die wir nicht lesen konnten)
                    /* 22.11.: Ein Block mit verworfenen Rahmen (Pruefsumme) oder ohne lesbaren Messsatz wird erst
                       einmal NICHT quittiert, damit das Band ihn erneut schickt. Aber nie endlos: sonst blockiert
                       ein einziger kaputter Block den Abgleich fuer immer. Leer: 3 Versuche, Teilverlust: 1. */
                    let tokHex = inner[13..<21].map { String(format: "%02x", $0) }.joined()
                    let lost = dropped - blockDropStart
                    /* 22.11. (echtes MG): leere Bloecke OHNE verworfene Rahmen sind normal ("hier ist nichts",
                       z. B. nach dem Zurueckholen) -> sofort quittieren. Neu anfordern nur bei Pruefsummen-Verlust. */
                    if lost > 0 {
                        let n = (refusals[tokHex] ?? 0) + 1; refusals[tokHex] = n
                        if n <= 2 {
                            log("Block mit \(lost) verworfenen Rahmen, wird neu angefordert (Versuch \(n))")
                            retryBlock = true; endDrain(sendAbort: true); break
                        }
                        log("Block nach \(n - 1) Versuchen quittiert: \(blockRecords) Messungen, \(lost) Rahmen verloren")
                    } else if blockRecords == 0 { emptyBlocks += 1 }
                    refusals[tokHex] = nil; blockDropStart = dropped
                    lastTokenSig = tokHex
                    blockRecords = 0
                    drainBatches += 1
                    /* 23.12.: Nur quittieren, wenn der Block WIRKLICH auf dem iPhone liegt (z. B. Speicher voll).
                       Sonst bleibt er auf dem Band und kommt beim naechsten Abgleich wieder. */
                    if !flush() { log("Sichern fehlgeschlagen (Speicher voll?): Block bleibt auf dem Band"); buf.removeAll(keepingCapacity: true); endDrain(sendAbort: true); break }
                    write(WProto.batchAck(seq: nextSeq(), token: Array(inner[13..<21]), gen: gen))   // ... dann quittieren
                } else if inner[2] == 3 { endDrain(sendAbort: false) }
            case 0x24:   // Befehlsantwort: [type][seq][cmd][origSeq][result]
                if inner.count >= 5 && (inner[2] == 123 || inner[2] == 124 || inner[2] == 139) {
                    onEvent?("ecgAck", ["op": Int(inner[2]), "result": Int(inner[4])])
                    if inner[2] == 123 && ecgStage == 1 {
                        ecgStage = 0
                        if inner[4] == 1 {
                            sendLive(139, [1, 1])
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.sendLive(124, [1, 2]) }
                        } else { ecgOn = false; log("EKG: Handgelenk abgelehnt") }
                    }
                }
            case 0x2B where inner.count >= 2 && (inner[1] == 17 || inner[1] == 16):
                if inner[1] == 17 { onEvent?("ecg", ["hex": inner.map { String(format: "%02x", $0) }.joined()]) }
            case 0x28, 0x2B:
                lastRt = Date()
                if let h = AtlasBand.rtHr(inner) {
                    lastHr = h; lastHrAt = Date()
                    if hrSession { hrBuf.append(["t": Date().timeIntervalSince1970 * 1000, "hr": h], urgent: !appActive) }
                }
                if appActive { onEvent?("rt", ["hex": inner.map { String(format: "%02x", $0) }.joined()]) }
                requestDrain("periodic")                 // alle 15 min abholen, auch im Hintergrund
            case 0x30:
                if inner.count > 2 && inner[2] == 13 { onEvent?("rtcLost", [:]); setClock("Band meldet Uhr verloren") }
                // Gen5 BATTERY_LEVEL (Event 3): Nutzlast ab inner 12, Ladestand u16 in Zehntel-% @1, mV u16 @5
                if gen == 5 && inner.count >= 19 && inner[2] == 3 {
                    let soc = Double(Int(inner[13]) | Int(inner[14]) << 8) / 10, mv = Int(inner[17]) | Int(inner[18]) << 8
                    if soc >= 0 && soc <= 100 { onEvent?("battery", ["pct": soc, "mv": mv, "at": Date().timeIntervalSince1970 * 1000]) }
                }
                requestDrain("event")
            default: break
            }
        }
    }

    // MARK: Abgleich
    // secPerPage: 13.6 normal, 1.0 wenn die Roh-Aufzeichnung lief (~3600 Seiten/h)
    func recover(hours: Double, secPerPage: Double = 13.6) {
        recoverPages = max(0, min(131072 - 2000, Int((hours * 3600 / max(1, secPerPage)).rounded())))
        log("Zurueckholen angefordert: \(Int(hours)) h = \(recoverPages) Seiten"); requestDrain("manual")
    }
    /* Ein Abgleich ohne Daten seit 9 s ist vorbei, auch wenn iOS den Waechter eingefroren hatte. */
    private func endStaleDrain() {
        if draining && Date().timeIntervalSince(lastData) > 9 { log("haengender Abgleich beendet"); endDrain(sendAbort: true) }
    }
    func requestDrain(_ reason: String) {
        endStaleDrain()
        guard ready, !draining else { return }
        // Waehrend einer Cardio-Aufnahme kein automatischer Abgleich: er schaltet den Live-Puls ab
        if holdDrain && reason != "manual" { return }
        let el = Date().timeIntervalSince1970 - lastDrainAt
        let floor: Double = reason == "event" || reason == "periodic" ? 300 : (reason == "manual" || reason == "continue") ? 0 : 90
        if el < floor { return }
        draining = true; capped = false; drainStart = Date(); lastData = Date(); drainRecords = 0; drainBatches = 0; blockRecords = 0; blockDropStart = dropped; emptyBlocks = 0
        /* 21.11.: Laeuft die Hintergrundzeit ab, den Abgleich SAUBER beenden (sichern, Live-Puls an).
           Vorher blieb "draining" haengen: iOS fror die App ein, der 9-s-Waechter lief nie, jeder
           weitere Abgleich wurde abgelehnt und nachts kam nichts mehr an. */
        if bgTask == .invalid { bgTask = UIApplication.shared.beginBackgroundTask(withName: "atlas.drain") { [weak self] in
            guard let s = self else { return }
            if s.draining { s.log("Hintergrundzeit abgelaufen: Abgleich gesichert, geht spaeter weiter"); s.endDrain(sendAbort: true) }
            s.endBg() } }
        log("Abgleich (\(reason))"); emitState()
        if liveOn { sendLive(0x03, [0]) }
        var cmds: [(UInt8, [UInt8])]
        if needHello {
            needHello = false
            cmds = gen == 5 ? [(0x91, [0x01]), (0x22, []), (0x16, [])]
                            : [(0x23, [0x00]), (0x4C, [0x00]), (0x22, [0x00]), (0x43, [0x01]), (0x16, [0x00])]
            seq = gen == 5 ? 0 : 0xFF          // erste Nummer: Gen4 0, Gen5 1 (wie der echte Mitschnitt)
        } else {
            cmds = gen == 5 ? [(0x22, []), (0x16, [])] : [(0x22, [0x00]), (0x16, [0x00])]
        }
        for (i, c) in cmds.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14 * Double(i)) { [weak self] in self?.send(c.0, c.1) }
        }
    }
    private var lastAdoptTry = Date.distantPast
    private func onTick() {
        if peripheral == nil && Date().timeIntervalSince(lastAdoptTry) > 30 { lastAdoptTry = Date(); connectKnown() }
        if draining {
            if Date().timeIntervalSince(lastData) > 9 { endDrain(sendAbort: true) }
            else if Date().timeIntervalSince(drainStart) > 900 { capped = true; endDrain(sendAbort: true) }
            else if buf.count > 0 && Date().timeIntervalSince(lastData) > 2 { flush() }
        }
        if ready && Date().timeIntervalSince(lastLink) > 10 { lastLink = Date(); sendLive(0x01, [0]) }
        // Ausweichweg nur fuers 4.0. Beim MG schaltet 107 die ROH-Aufzeichnung ein (~3600 statt
        // ~265 Seiten/h): Abgleich 15x langsamer, Ringspeicher ~1,5 statt ~20 Tage (wearable5.0 §17).
        if gen == 4 && liveOn && !optical && Date().timeIntervalSince(lastRt) > 10 && Date().timeIntervalSince(liveSince) > 10 { optical = true; sendLive(0x6B, [1, 1]) }
        if gen == 4 && liveOn && !r10 && Date().timeIntervalSince(lastRt) > 10 && Date().timeIntervalSince(liveSince) > 20 { r10 = true; sendLive(0x3F, [1]) }
    }
    private func endDrain(sendAbort: Bool) {
        if sendAbort { send(0x14, [0]) }
        flush(); closeSegment()
        draining = false; lastDrainAt = Date().timeIntervalSince1970
        // 14.10.: Das Band liefert je Durchgang nur einen Block (~1000 Messungen). Mit 15 min Pause
        // dazwischen holte die App nach einer Nacht ohne Abgleich kaum mehr ab, als neu dazukam.
        // Volle Bloecke: sofort weiter abholen, bis der Rueckstand weg ist.
        if drainRecords >= 600 { capped = true }
        // Schutz (17.10.): nie endlos weiter abholen. Hoechstens 40 Durchgaenge am Stueck, und Stopp,
        // wenn das Band dreimal genau dieselbe Menge liefert (sieht nach wiederholtem Block aus).
        if capped {
            contN += 1
            let sig = lastTokenSig.isEmpty ? "\(drainRecords)/\(drainBatches)" : lastTokenSig   // gleicher Lesezeiger = echte Wiederholung
            sameN = (sig == lastSig) ? sameN + 1 : 0; lastSig = sig
            if contN > 40 || sameN >= 2 { log("Nachholen gestoppt (\(contN) Durchgaenge, gleich: \(sameN))"); capped = false; contN = 0; sameN = 0 }
        } else { contN = 0; sameN = 0; lastSig = "" }
        log("Abgleich fertig: \(drainRecords) Messungen, \(drainBatches) Bloecke\(emptyBlocks > 0 ? " (\(emptyBlocks) leer)" : "")\(capped ? " (geht weiter)" : "")\(dropped > 0 ? ", verworfene Rahmen gesamt \(dropped)" : "")")
        onEvent?("drained", ["records": drainRecords, "capped": capped]); emitState()
        if !clockSet && !capped && ready { setClock("nach dem Abgleich") }
        if liveWanted && ready { liveStreams(true) }   // Live-Puls als Lebenszeichen auch im Hintergrund (wie NOOP)
        if retryBlock && ready { retryBlock = false; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.requestDrain("continue") } }
        else if capped && ready { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.requestDrain("continue") } }
        else { endBg() }
    }
    private func endBg() { if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask); bgTask = .invalid } }

    // MARK: Live-Puls (nur bei offener App)
    private var liveSince = Date()
    func setLive(_ on: Bool) {
        liveWanted = on
        guard ready else { return }
        if on { liveSince = Date(); if !draining { liveStreams(true) } }
        else if !on { liveStreams(false) }
    }
    private func liveStreams(_ on: Bool) {
        sendLive(0x03, [on ? 1 : 0])
        if r10 { sendLive(0x3F, [on ? 1 : 0]) }
        if !on && optical { sendLive(0x6B, [1, 0]); optical = false; r10 = false }
        liveOn = on
    }

    // MARK: Speicher: Segmente [u16 Laenge][Rahmen-Inhalt]...
    @discardableResult private func flush() -> Bool {
        guard buf.count > 0 else { return true }
        if seg == nil {
            // Generation im Namen: ein Block wird immer mit dem Leser SEINES Bandes verarbeitet,
            // auch wenn nach einem Neustart oder Bandwechsel ein anderes verbunden ist
            let u = AtlasBand.dir.appendingPathComponent(String(format: "open-%.0f-g%d.bin", Date().timeIntervalSince1970 * 1000, gen))
            FileManager.default.createFile(atPath: u.path, contents: nil)
            seg = try? FileHandle(forWritingTo: u); segURL = u; segBytes = 0
        }
        guard let h = seg else { return false }
        // write(contentsOf:) meldet einen Fehler; das alte write() beendet die App bei vollem Speicher
        do { let end = try h.seekToEnd(); do { try h.write(contentsOf: buf); try h.synchronize() } catch { try? h.truncate(atOffset: end); return false } } catch { return false }
        segBytes += buf.count; buf.removeAll(keepingCapacity: true)
        if segBytes > 2_000_000 { closeSegment() }
        return true
    }
    private func closeSegment() {
        guard let h = seg, let u = segURL else { return }
        h.closeFile(); seg = nil; segURL = nil
        let dst = AtlasBand.dir.appendingPathComponent(u.lastPathComponent.replacingOccurrences(of: "open-", with: "seg-"))
        try? FileManager.default.moveItem(at: u, to: dst)
    }
    func closedSegments() -> [URL] {
        let fs = (try? FileManager.default.contentsOfDirectory(at: AtlasBand.dir, includingPropertiesForKeys: nil)) ?? []
        return fs.filter { $0.lastPathComponent.hasPrefix("seg-") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    /* Nach einem Absturz liegen evtl. offene Segmente: beim Start abschliessen. */
    func recoverOpen() {
        let fs = (try? FileManager.default.contentsOfDirectory(at: AtlasBand.dir, includingPropertiesForKeys: nil)) ?? []
        for u in fs where u.lastPathComponent.hasPrefix("open-") && u != segURL {
            try? FileManager.default.moveItem(at: u, to: AtlasBand.dir.appendingPathComponent(u.lastPathComponent.replacingOccurrences(of: "open-", with: "seg-")))
        }
    }
    func takeSegment() -> (String, Data)? {
        if closedSegments().isEmpty && !draining { flush(); closeSegment() }
        guard let u = closedSegments().first, let d = try? Data(contentsOf: u) else { return nil }
        return (u.lastPathComponent, d)
    }
    func commit(_ name: String) {
        guard name.hasPrefix("seg-"), !name.contains("/") else { return }
        try? FileManager.default.removeItem(at: AtlasBand.dir.appendingPathComponent(name))
    }
}

// MARK: Bruecke zur Web-App
@objc(AtlasBandPlugin)
public class AtlasBandPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "AtlasBandPlugin"
    public let jsName = "AtlasBand"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "configure", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pair", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "forget", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "status", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncNow", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setLive", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "read", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "commit", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "steps", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hrStart", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hrStop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hrFixes", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hrClear", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "ecg", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "recover", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "logTail", returnType: CAPPluginReturnPromise),
    ]
    override public func load() {
        let b = AtlasBand.shared
        b.onEvent = { [weak self] name, data in self?.notifyListeners(name, data: data) }
        b.start()
    }
    @objc func configure(_ call: CAPPluginCall) {
        DispatchQueue.main.async { AtlasBand.shared.configure(id: call.getString("deviceId")); call.resolve(AtlasBand.shared.status()) } }
    @objc func pair(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.pair(); call.resolve() } }
    @objc func forget(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.forget(); call.resolve() } }
    @objc func status(_ call: CAPPluginCall) { DispatchQueue.main.async { call.resolve(AtlasBand.shared.status()) } }
    @objc func syncNow(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.requestDrain("manual"); call.resolve(AtlasBand.shared.status()) } }
    @objc func hrStart(_ call: CAPPluginCall) {
        DispatchQueue.main.async { let b = AtlasBand.shared; b.hrStart(keep: call.getBool("keep") ?? false)
            call.resolve(["seq": b.hrBuf.seq, "session": b.hrSession]) } }
    @objc func hrStop(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.hrStop(); call.resolve() } }
    @objc func hrClear(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.hrStop(); AtlasBand.shared.hrBuf.clear(); call.resolve() } }
    @objc func hrFixes(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let b = AtlasBand.shared
            let r = b.hrBuf.after(call.getInt("after") ?? 0, limit: max(100, min(call.getInt("limit") ?? 5000, 20000)))
            call.resolve(["fixes": r.items, "more": r.more, "seq": b.hrBuf.seq, "session": b.hrSession])
        }
    }
    @objc func logTail(_ call: CAPPluginCall) { DispatchQueue.main.async { call.resolve(["lines": AtlasBand.shared.logTail(call.getInt("n") ?? 400)]) } }
    @objc func recover(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.recover(hours: call.getDouble("hours") ?? 36, secPerPage: call.getDouble("secPerPage") ?? 13.6); call.resolve(AtlasBand.shared.status()) } }
    @objc func ecg(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.ecg(on: call.getBool("on") ?? false, wrist: call.getInt("wrist") ?? 2); call.resolve() } }
    @objc func setLive(_ call: CAPPluginCall) { DispatchQueue.main.async { AtlasBand.shared.setLive(call.getBool("on") ?? false); call.resolve() } }
    @objc func read(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let r = AtlasBand.shared.takeSegment() else { call.resolve([:]); return }
            let g = r.0.contains("-g5.") ? 5 : r.0.contains("-g4.") ? 4 : AtlasBand.shared.gen
            call.resolve(["name": r.0, "b64": r.1.base64EncodedString(), "gen": g])
        }
    }
    /* Schritte vom iPhone-Schrittzaehler (CoreMotion, ohne Apple Health): je Zeitfenster
       (Standard 1 h) zwischen from und to (Unix-Sekunden). iOS haelt ~7 Tage vor. */
    private let pedo = CMPedometer()
    @objc func steps(_ call: CAPPluginCall) {
        guard CMPedometer.isStepCountingAvailable() else { call.resolve(["available": false]); return }
        let st = CMPedometer.authorizationStatus()
        if st == .denied || st == .restricted { call.resolve(["available": true, "denied": true]); return }
        let to = call.getDouble("to") ?? Date().timeIntervalSince1970
        let bucket = max(600, call.getDouble("bucket") ?? 3600)
        let from = max(call.getDouble("from") ?? (to - 7 * 86400), to - 7 * 86400)
        var t = floor(from / bucket) * bucket, out: [[String: Any]] = []
        func next() {
            if t >= to { call.resolve(["available": true, "buckets": out]); return }
            let a = Date(timeIntervalSince1970: t), b = Date(timeIntervalSince1970: min(t + bucket, to))
            pedo.queryPedometerData(from: a, to: b) { data, _ in
                DispatchQueue.main.async {
                    if let n = data?.numberOfSteps.intValue { out.append(["t": t, "steps": n]) }
                    t += bucket; next()
                }
            }
        }
        next()
    }
    @objc func commit(_ call: CAPPluginCall) {
        DispatchQueue.main.async { AtlasBand.shared.commit(call.getString("name") ?? ""); call.resolve() } }
}

/* Registriert das Plugin in der Bruecke (lokale Plugins im App-Ziel). */
class AtlasViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(AtlasBandPlugin())
        bridge?.registerPluginInstance(AtlasGeoPlugin())
        // Kein Gummiband-Effekt: sonst rutschen fixierte Elemente (Leiste, Mikrofon) beim Scrollen weg
        webView?.scrollView.bounces = false
        webView?.scrollView.alwaysBounceVertical = false
        webView?.scrollView.alwaysBounceHorizontal = false
        // App statt Website: kein Rollbalken, Flaeche bis an jeden Rand, Hintergrund wie in der App
        webView?.scrollView.showsVerticalScrollIndicator = false
        webView?.scrollView.showsHorizontalScrollIndicator = false
        webView?.scrollView.contentInsetAdjustmentBehavior = .never
        let bg = UIColor(red: 14/255, green: 15/255, blue: 17/255, alpha: 1)
        view.backgroundColor = bg
        webView?.backgroundColor = bg
        webView?.scrollView.backgroundColor = bg
        // Vom Mac aus untersuchbar (Safari > Entwickler > iPhone), ab iOS 16.4
        if #available(iOS 16.4, *) { webView?.isInspectable = true }
    }
    override open var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override open var shouldAutorotate: Bool { false }
}
