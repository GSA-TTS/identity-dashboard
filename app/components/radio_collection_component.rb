# A radio button input collection component for SimpleForm, rendered as an NDS radio group.
class RadioCollectionComponent < ViewComponent::Base
  attr_reader :form, :describedby, :model_method, :inputs, :default, :disabled

  # @param form [SimpleForm]
  # @param describedby [String] a proper value for `aria-describedby`
  # @param model_method [Symbol] such that the database has an associated column
  # @param inputs [Hash] hash where key is the label and value is the input value
  # @param options [Hash] additional options:

  # @option options [String] :default to pre-select one of the inputs, should match an input value
  # @option options [Boolean] :disabled whether this field is disabled
  # @option options [Boolean,nil] :additional_descriptions whether to pull additional descriptions
  #    for each radio option. This will look for I18n key formatted like
  #    "#\\{form_object_class_pluralized_with_underscores}.#\\{input_value}_description"
  def initialize(form:, describedby:, model_method:, inputs:, **options)
    @form = form
    @describedby = describedby
    @model_method = model_method
    @inputs = inputs
    @default = options[:default]
    @disabled = options[:disabled]
    @additional_descriptions = options[:additional_descriptions]
  end

  def button_and_label_for(input)
    label = if IdentityConfig.store.prod_like_env
              label_with_description(input, "#{input.value}_prod_description")
            elsif @additional_descriptions
              label_with_description(input, "#{input.value}_description")
            else
              input.label(class: 'radio__label')
            end
    button_for(input) + label
  end

  private

  def button_for(input)
    # The disabled state only applies to fields that can't be changed; submit buttons are never
    # disabled.
    input.radio_button(class: 'radio__input', disabled: disabled)
  end

  # The use of `html_safe` is acceptable here because the label text is escaped and the
  # description comes from our own translation files.
  def label_with_description(input, key)
    description = sanitize I18n.t("#{form.object.class.to_s.tableize}.#{key}")
    input.label(class: 'radio__label') do
      safe_join(
        [
          tag.span(input.text, class: 'radio__label-text'),
          tag.span(description, class: 'radio__label-description'),
        ],
        ' ',
      )
    end
  end
end
