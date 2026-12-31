SimpleForm.browser_validations = false
# Components used by the NDS wrappers below. Every field gets a visible label above the control, a
# hint, and an inline error, and the control points at both with `aria-describedby`.
module NdsSimpleFormComponents
  def nds_hint(_wrapper_options = nil)
    return unless has_hint?

    template.content_tag(:p, hint, id: nds_describedby_id(:hint), class: 'usa-hint')
  end

  def nds_error(_wrapper_options = nil)
    return unless options[:error] != false && has_errors?

    template.content_tag(:p, id: nds_describedby_id(:error), class: 'usa-error-message') do
      template.safe_join(
        [
          NDS::IconComponent.new(icon: :error, size: 20).render_in(template),
          template.content_tag(:span, full_error_text),
        ],
      )
    end
  end

  def nds_describedby(_wrapper_options = nil)
    ids = []
    ids << nds_describedby_id(:hint) if has_hint?
    ids << nds_describedby_id(:error) if options[:error] != false && has_errors?
    existing = input_html_options[:'aria-describedby']
    ids.unshift(existing) if existing.present?
    input_html_options[:'aria-describedby'] = ids.join(' ') if ids.any?
    input_html_options[:'aria-invalid'] ||= has_errors?.to_s if required_field?
    nil
  end

  private

  def nds_describedby_id(kind)
    "#{object_name}_#{reflection_or_attribute_name}_#{kind}"
  end
end
SimpleForm::Inputs::Base.include(NdsSimpleFormComponents)

SimpleForm.setup do |config|
  config.button_class = 'usa-button'
  config.boolean_label_class = nil
  config.error_notification_tag = :div
  config.error_notification_class = 'usa-alert usa-alert--error'

  # Label above the control; hint between them; error below. Required fields are marked in the
  # label and with `aria-required`. Nothing is ever disabled to prevent submission; the server
  # validates and the error appears inline.
  config.wrappers :nds, tag: 'div', class: 'portal-field usa-form-group',
                        error_class: 'usa-form-group--error' do |b|
    b.use :html5
    b.optional :maxlength
    b.optional :pattern
    b.optional :min_max
    b.optional :readonly
    b.use :nds_describedby
    b.use :label, class: 'usa-label'
    b.use :nds_hint
    b.use :input, error_class: 'usa-input--error'
    b.use :nds_error
  end

  config.default_wrapper = :nds
  config.label_text = lambda do |label, required, _explicit_label|
    label + required.html_safe
  end
end
