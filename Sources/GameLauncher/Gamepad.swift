import SwiftUI
import GameController

enum PadDir { case left, right, up, down }

enum PadFamily { case xbox, playstation, other }

/// Nomes dos botões conforme o tipo de controle (Xbox: A B X Y · PlayStation: ✕ ○ □ △).
struct PadLabels {
    var confirm = "A", back = "B", x = "X", y = "Y", menu = "Menu", lb = "LB", rb = "RB"
}

/// O que cada tela quer fazer quando o controle é usado.
struct PadHandler {
    var move: ((PadDir) -> Void)?
    var select: (() -> Void)?      // A
    var back: (() -> Void)?        // B
    var x: (() -> Void)?           // X
    var y: (() -> Void)?           // Y
    var start: (() -> Void)?       // Menu / +
    var shoulder: ((Int) -> Void)? // LB = -1, RB = +1
}

/// Central do controle (Xbox One, Switch Pro, PlayStation...). A tela que estiver por cima recebe os botões.
/// O controle só age quando o launcher é o app da frente — assim não atrapalha quando você está jogando.
final class Gamepad: ObservableObject {
    static let shared = Gamepad()
    @Published private(set) var connected = false
    @Published private(set) var family: PadFamily = .other

    /// Rótulos dos botões para mostrar nas dicas da tela (já considera "trocar A/B").
    var labels: PadLabels {
        var l = PadLabels()
        if family == .playstation { l = PadLabels(confirm: "✕", back: "○", x: "□", y: "△", menu: "Options", lb: "L1", rb: "R1") }
        if swapAB { swap(&l.confirm, &l.back) }
        return l
    }

    private var stack: [(id: String, handler: PadHandler)] = []
    private var dpadDir: PadDir?
    private var stickDir: PadDir?
    private var activeDir: PadDir?
    private var timer: Timer?
    private var dpadHeld: [PadDir] = []     // direcionais segurados, na ordem em que foram apertados
    private var lastFire: TimeInterval = 0

    private var swapAB: Bool { UserDefaults.standard.bool(forKey: "padSwapAB") }
    private var handler: PadHandler? { stack.last?.handler }

    private init() {
        // Recebe os botões mesmo com o launcher em segundo plano (o jogo na frente) — só usado para o print.
        GCController.shouldMonitorBackgroundEvents = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in
            if let c = n.object as? GCController { self?.attach(c) }
            self?.refresh()
        }
        nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        GCController.controllers().forEach(attach)
        refresh()
    }

    private func refresh() {
        let list = GCController.controllers()
        connected = !list.isEmpty
        let cat = (list.first?.productCategory ?? "").lowercased()
        if cat.contains("dualsense") || cat.contains("dualshock") || cat.contains("playstation") { family = .playstation }
        else if cat.contains("xbox") { family = .xbox }
        else { family = .other }
    }

    func push(_ id: String, _ h: PadHandler) {
        stack.removeAll { $0.id == id }
        stack.append((id, h))
    }

    func remove(_ id: String) { stack.removeAll { $0.id == id } }

    // MARK: Ligação com o controle físico
    private func attach(_ c: GCController) {
        guard let pad = c.extendedGamepad else { return }

        // Direcional: cada botão separado (sem ler "diagonal" como duas direções)
        pad.dpad.left.pressedChangedHandler = { [weak self] _, _, p in self?.dpadPress(.left, p) }
        pad.dpad.right.pressedChangedHandler = { [weak self] _, _, p in self?.dpadPress(.right, p) }
        pad.dpad.up.pressedChangedHandler = { [weak self] _, _, p in self?.dpadPress(.up, p) }
        pad.dpad.down.pressedChangedHandler = { [weak self] _, _, p in self?.dpadPress(.down, p) }
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in self?.stickMoved(x, y) }
        pad.buttonA.pressedChangedHandler = { [weak self] _, _, p in
            guard p, let s = self else { return }
            s.fire { s.swapAB ? $0.back?() : $0.select?() }
        }
        pad.buttonB.pressedChangedHandler = { [weak self] _, _, p in
            guard p, let s = self else { return }
            s.fire { s.swapAB ? $0.select?() : $0.back?() }
        }
        // Botão do símbolo do Xbox (Guide/Home): tira print enquanto houver jogo aberto.
        if let home = pad.buttonHome {
            home.preferredSystemGestureState = .disabled   // pede ao macOS para não "roubar" o botão
            home.pressedChangedHandler = { [weak self] _, _, p in if p { self?.guidePressed() } }
        }
        // Botão de captura: Create (PS5), Share (PS4) ou Share (Xbox Series) — também tira print.
        if let share = pad.buttonOptions {
            share.pressedChangedHandler = { [weak self] _, _, p in if p { self?.guidePressed() } }
        }
        if let xbox = c.physicalInputProfile as? GCXboxGamepad, let share = xbox.buttonShare {
            share.pressedChangedHandler = { [weak self] _, _, p in if p { self?.guidePressed() } }
        }
        pad.buttonX.pressedChangedHandler = { [weak self] _, _, p in if p { self?.fire { $0.x?() } } }
        pad.buttonY.pressedChangedHandler = { [weak self] _, _, p in if p { self?.fire { $0.y?() } } }
        pad.buttonMenu.pressedChangedHandler = { [weak self] _, _, p in if p { self?.fire { $0.start?() } } }
        pad.leftShoulder.pressedChangedHandler = { [weak self] _, _, p in if p { self?.fire { $0.shoulder?(-1) } } }
        pad.rightShoulder.pressedChangedHandler = { [weak self] _, _, p in if p { self?.fire { $0.shoulder?(1) } } }
    }

    private func dpadPress(_ d: PadDir, _ pressed: Bool) {
        dpadHeld.removeAll { $0 == d }
        if pressed { dpadHeld.append(d) }
        dpadDir = dpadHeld.last
        updateDir()
    }

    /// Analógico com "histerese": precisa empurrar bem para registrar, só solta quando voltar quase ao centro,
    /// e diagonais são ignoradas (antes elas pulavam de uma direção para outra e andavam casas a mais).
    private func stickMoved(_ x: Float, _ y: Float) {
        let mag = max(abs(x), abs(y))
        var candidate: PadDir?
        if mag > 0.65 {
            if abs(x) > abs(y) * 1.4 { candidate = x > 0 ? .right : .left }
            else if abs(y) > abs(x) * 1.4 { candidate = y > 0 ? .up : .down }
        }
        if stickDir == nil { stickDir = candidate }
        else if mag < 0.35 { stickDir = nil }
        else if let c = candidate { stickDir = c }
        updateDir()
    }

    private var lastGuide: TimeInterval = 0

    private func guidePressed() {
        guard UserDefaults.standard.bool(forKey: "padScreenshot") else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastGuide > 0.5 else { return }   // evita print duplo (alguns controles aparecem 2x)
        lastGuide = now
        Task { @MainActor in
            if GameStore.shared.foregroundGame != nil { GameStore.shared.takeScreenshot() }
        }
    }

    /// Dispara a direção e repete enquanto o botão estiver segurado.
    private func updateDir() {
        let d = dpadDir ?? stickDir
        guard d != activeDir else { return }
        activeDir = d
        timer?.invalidate(); timer = nil
        guard let d else { return }
        fire { $0.move?(d) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.timer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in
                self?.fire { $0.move?(d) }
            }
        }
    }

    /// Só age se o launcher estiver na frente e sem janelinha/busca rápida aberta por cima.
    private func fire(_ action: (PadHandler) -> Void) {
        guard NSApp.isActive, let h = handler else { return }
        // Alguns controles aparecem duas vezes no macOS: ignora o evento repetido em menos de 50 ms.
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFire > 0.05 else { return }
        lastFire = now
        if let w = NSApp.keyWindow, w.attachedSheet != nil || w is KeyPanel { return }
        action(h)
    }
}
