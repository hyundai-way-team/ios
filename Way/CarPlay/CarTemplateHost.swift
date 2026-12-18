import CarPlay
import WayCarScreens

@MainActor
final class CarTemplateHost: NSObject, CarScreenHost, CPInterfaceControllerDelegate {
  private let controller: CPInterfaceController
  private weak var scene: CPTemplateApplicationScene?
  private let session: CarSession
  private let root = CPListTemplate(title: "WAY 픽업", sections: [])
  private var info: CPInformationTemplate?
  private var alert: CPAlertTemplate?

  init(controller: CPInterfaceController, scene: CPTemplateApplicationScene, session: CarSession) {
    self.controller = controller
    self.scene = scene
    self.session = session
    super.init()
    controller.delegate = self
    controller.setRootTemplate(root, animated: false, completion: nil)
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
    controller.pushTemplate(template, animated: true, completion: nil)
  }

  func updateInfo(_ content: CarInfoContent) {
    guard let info else { return }
    CarTemplates.update(info, with: content) { [weak self] action in self?.perform(action) }
  }

  func showPickup(_ content: CarInfoContent) {
    if controller.templates.count > 1 { controller.popToRootTemplate(animated: false, completion: nil) }
    pushInfo(content)
  }

  func popToHome() {
    info = nil
    controller.popToRootTemplate(animated: true, completion: nil)
  }

  func presentAlert(_ content: CarAlertContent) {
    let template = CarTemplates.alert(content) { [weak self] action in self?.perform(action) }
    alert = template
    controller.presentTemplate(template, animated: true, completion: nil)
  }

  func dismissAlert() {
    guard alert != nil else { return }
    alert = nil
    controller.dismissTemplate(animated: true, completion: nil)
  }

  func open(_ url: URL) {
    scene?.open(url, options: nil, completionHandler: nil)
  }

  func templateDidAppear(_ aTemplate: CPTemplate, animated: Bool) {
    guard aTemplate === root, controller.topTemplate === root, info != nil else { return }
    info = nil
    session.didReturnHome()
  }

  private func select(_ id: String) {
    Task { await session.select(id) }
  }

  private func perform(_ action: CarAction) {
    Task { await session.perform(action) }
  }
}
