import CarPlay
import WayCarScreens

@MainActor
enum CarTemplates {
  static func sections(_ content: CarHomeContent, onSelect: @escaping @MainActor (String) -> Void) -> [CPListSection] {
    content.sections.map { section in
      let rows = section.items.map { item in
        let row = CPListItem(text: item.text, detailText: item.detail)
        row.accessoryType = .disclosureIndicator
        row.handler = { _, completion in
          onSelect(item.id)
          completion()
        }
        return row
      }
      return CPListSection(items: rows, header: section.title, sectionIndexTitle: nil)
    }
  }

  static func items(_ content: CarInfoContent) -> [CPInformationItem] {
    content.items.map { CPInformationItem(title: $0.title, detail: $0.detail) }
  }

  static func buttons(_ content: CarInfoContent, onAction: @escaping @MainActor (CarAction) -> Void) -> [CPTextButton] {
    content.buttons.map { button in
      CPTextButton(title: button.title, textStyle: textStyle(button.style)) { _ in onAction(button.action) }
    }
  }

  static func information(_ content: CarInfoContent, onAction: @escaping @MainActor (CarAction) -> Void) -> CPInformationTemplate {
    CPInformationTemplate(title: content.title, layout: .leading, items: items(content), actions: buttons(content, onAction: onAction))
  }

  static func update(_ template: CPInformationTemplate, with content: CarInfoContent, onAction: @escaping @MainActor (CarAction) -> Void) {
    if template.title != content.title { template.title = content.title }
    template.items = items(content)
    template.actions = buttons(content, onAction: onAction)
  }

  static func alert(_ content: CarAlertContent, onAction: @escaping @MainActor (CarAction) -> Void) -> CPAlertTemplate {
    CPAlertTemplate(
      titleVariants: [content.title],
      actions: content.buttons.map { button in
        CPAlertAction(title: button.title, style: alertStyle(button.style)) { _ in onAction(button.action) }
      }
    )
  }

  static func textStyle(_ style: CarButtonStyle) -> CPTextButtonStyle {
    switch style {
    case .normal: .normal
    case .confirm: .confirm
    case .cancel, .destructive: .cancel
    }
  }

  static func alertStyle(_ style: CarButtonStyle) -> CPAlertAction.Style {
    switch style {
    case .normal, .confirm: .default
    case .cancel: .cancel
    case .destructive: .destructive
    }
  }
}
