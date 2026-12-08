import UIKit

enum TextFieldStyles {
	case error
	case normal
}

class Textfield: XS2ATextfield, UITextFieldDelegate {
	let insets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 15)

	func setupStyling() {
		/// Only user input triggers this, not setting the text programmatically (e.g. autofill)
		self.addTarget(self, action: #selector(valueChangedByUser), for: .editingChanged)

		self.clipsToBounds = true
		self.tintColor = XS2A.shared.styleProvider.tintColor
		self.backgroundColor = XS2A.shared.styleProvider.inputBackgroundColor
		self.layer.cornerRadius = XS2A.shared.styleProvider.inputBorderRadius
		self.layer.borderWidth = XS2A.shared.styleProvider.inputBorderWidth
		self.layer.borderColor = XS2A.shared.styleProvider.inputBorderColor.cgColor
		self.font = XS2A.shared.styleProvider.font.getFont(ofSize: 20, ofWeight: nil)
		self.textColor = XS2A.shared.styleProvider.inputTextColor
		self.heightAnchor.constraint(equalToConstant: 50).isActive = true
	}
	
	override open func textRect(forBounds bounds: CGRect) -> CGRect {
		return bounds.inset(by: insets)
	}

	override open func placeholderRect(forBounds bounds: CGRect) -> CGRect {
		return bounds.inset(by: insets)
	}

	override open func editingRect(forBounds bounds: CGRect) -> CGRect {
		return bounds.inset(by: insets)
	}
	
	func textFieldShouldReturn(_ textField: UITextField) -> Bool {
		let shouldReturn = parentDelegate?.textFieldShouldReturn(textField)
		
		return shouldReturn ?? false
	}

	
	override init(frame: CGRect) {
		super.init(frame: frame)
		delegate = self
		setupStyling()
	}

	required init(coder aDecoder: NSCoder) {
		super.init(coder: aDecoder)!
		delegate = self
		setupStyling()
	}
	
	/// Only the first change of a field is reported, like the `{ once: true }` listener of the js-api.
	private var inputGivenReported = false

	@objc private func valueChangedByUser() {
		guard !inputGivenReported, let name = telemetryName else {
			return
		}

		inputGivenReported = true
		XS2A.shared.telemetry.log(.inputGiven(name))
	}

	func textFieldDidBeginEditing(_ textField: UITextField) {
		if let name = telemetryName {
			XS2A.shared.telemetry.log(.inputFocus(name))
		}

		if self.layer.borderWidth != XS2A.shared.styleProvider.inputBorderWidthActive ||
			self.layer.borderColor != XS2A.shared.styleProvider.tintColor.cgColor {
			self.layer.borderColor = XS2A.shared.styleProvider.tintColor.cgColor
			self.layer.borderWidth = XS2A.shared.styleProvider.inputBorderWidthActive
			self.layer.add(getBorderAnimation(type: .didStart), forKey: "Border")
		}
	}
	
	func textFieldDidEndEditing(_ textField: UITextField) {
		self.layer.borderWidth = XS2A.shared.styleProvider.inputBorderWidth
		self.layer.borderColor = XS2A.shared.styleProvider.inputBorderColor.cgColor
		self.layer.add(getBorderAnimation(type: .didEnd), forKey: "Border")
        parentDelegate?.textFieldDidEndEditing(textField)
	}
	
	func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
		return parentDelegate?.shouldBeginEditing() ?? true
	}
}
