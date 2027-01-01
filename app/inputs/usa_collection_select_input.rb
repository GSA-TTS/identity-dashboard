# A select with the design system's NDS styling.
class UsaCollectionSelectInput < SimpleForm::Inputs::CollectionSelectInput
  def input_html_classes
    super.push('usa-select').delete_if { |klass| klass == :usa_collection_select }
  end
end
