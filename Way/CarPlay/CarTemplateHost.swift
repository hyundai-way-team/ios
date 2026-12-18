import CarPlay
import OSLog
import WayCarScreens

private let carLog = Logger(subsystem: "com.kscho.way.ios", category: "carplay")

@MainActor
final class CarTemplateHost: NSObject, CarScreenHost, CPInterfaceControllerDelegate {
  private let controller: CPInterfaceController
  private weak var scene: CPTemplateApplicationScene?
  private let session: CarSession
  private let root = CPListTemplate(title: "WAY 픽업", sections: [])
  private var info: CPInformationTemplate?
  private var alert: CPAlertTemplate?
  private var lastMove: Task<Void, Never>?
  private var moving = 0

  init(controller: CPInterfaceController, scene: CPTemplateApplicationScene, session: CarSession) {
    self.controller = controller
    self.scene = scene
    self.session = session
    super.init()
    controller.delegate = self
    controller.setRootTemplate(root, animated: false) { @Sendable _, error in
      if let error { carLog.error("첫 화면 실패: \(error.localizedDescription, privacy: .public)") }
    }
  }

  func start() {
    Task { await session.attach(self) }
  }

  func showHome(_ content: CarHomeContent) {
    root.emptyViewTitleVariants = [content.emptyTitle]
    root.emptyViewSubtitleVariants = [content.emptySubtitle]
    root.updateSections(CarTemplates.sections(content) { [weak self] id in self?.select(id) })
  }

  func pushInfo(_ content: CarInfoContent) {
    let template = CarTemplates.information(content) { [weak self] action in self?.perform(action) }
    info = template
    move("정보 화면 올리기") { [controller] in
      if controller.templates.count > 1 { _ = try await controller.popToRootTemplate(animated: false) }
      _ = try await controller.pushTemplate(template, animated: true)
    }
  }

  func updateInfo(_ content: CarInfoContent) {
    guard let info else { return }
    CarTemplates.update(info, with: content) { [weak self] action in self?.perform(action) }
  }

  func showPickup(_ content: CarInfoContent) {
    pushInfo(content)
  }

  func popToHome() {
    info = nil
    move("첫 화면으로 내리기") { [controller] in
      guard controller.templates.count > 1 else { return }
      _ = try await controller.popToRootTemplate(animated: true)
    }
  }

  func presentAlert(_ content: CarAlertContent) {
    let template = CarTemplates.alert(content) { [weak self] action in self?.perform(action) }
    alert = template
    move("알림 띄우기") { [controller] in
      _ = try await controller.presentTemplate(template, animated: true)
    }
  }

  func dismissAlert() {
    guard alert != nil else { return }
    alert = nil
    move("알림 닫기") { [controller] in
      _ = try await controller.dismissTemplate(animated: true)
    }
  }

  func open(_ url: URL) {
    scene?.open(url, options: nil, completionHandler: nil)
  }

  func templateDidAppear(_ aTemplate: CPTemplate, animated: Bool) {
    guard aTemplate === root, moving == 0, info != nil, controller.topTemplate === root else { return }
    info = nil
    session.didReturnHome()
  }

  private func select(_ id: String) {
    guard moving == 0, controller.templates.count == 1 else { return }
    if session.screen != .home {
      info = nil
      session.didReturnHome()
    }
    Task { await session.select(id) }
  }

  private func perform(_ action: CarAction) {
    Task { await session.perform(action) }
  }

  private func move(_ what: String, _ change: @escaping @MainActor () async throws -> Void) {
    let previous = lastMove
    moving += 1
    lastMove = Task { [weak self] in
      await previous?.value
      do {
        try await change()
      } catch {
        carLog.error("\(what, privacy: .public) 실패: \(error.localizedDescription, privacy: .public)")
      }
      self?.moving -= 1
    }
  }
}
