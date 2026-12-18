import CarPlay

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
  private var host: CarTemplateHost?

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
    let model = AppModel.shared
    model.start()
    model.carScene = templateApplicationScene
    let host = CarTemplateHost(controller: interfaceController, scene: templateApplicationScene, session: model.carSession)
    self.host = host
    host.start()
  }

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
    let model = AppModel.shared
    model.carSession.detach()
    model.carScene = nil
    host = nil
  }
}
