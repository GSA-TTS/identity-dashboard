# Text-like inputs get the design system's input styling.
class StringInput < SimpleForm::Inputs::StringInput
  def input_html_classes
    super.push('usa-input')
  end
end
