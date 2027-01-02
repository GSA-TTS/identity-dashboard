# Fills in the guided setup of a SAML app from its metadata file.
# It comes between the protocol and authentication steps, and can be skipped.
class SamlMetadataController < AuthenticatedController
  layout 'service_config_wizard'

  before_action :check_enabled
  before_action -> { authorize WizardStep, policy_class: ServiceConfigPolicy }
  before_action :check_setup

  after_action :verify_authorized

  # The layout shows the progress of the guided setup, and this page belongs to this step
  helper_method def step
    'protocol'
  end

  def new; end

  def create
    @import = read_metadata
    render :review
  rescue SamlMetadataReader::Error => err
    @error = err.message
    render :new, status: :unprocessable_content
  end

  def update
    @import = SamlMetadataImport.new(**review_params, user: current_user)
    if @import.save
      flash[:success] = t('saml_metadata.saved')
      redirect_to service_config_wizard_path('authentication')
    else
      render :review, status: :unprocessable_content
    end
  rescue SamlMetadataReader::Error => err
    @error = err.message
    render :new, status: :unprocessable_content
  end

  private

  def read_metadata
    file = params[:metadata_file]
    return SamlMetadataImport.from_file(file, user: current_user) if file.respond_to?(:read)

    SamlMetadataImport.from_text(params[:metadata_text], user: current_user)
  end

  def review_params
    params.require(:saml_metadata_import).permit(
      :encoded_metadata, *SamlMetadataImport::FIELDS, fingerprints: []
    )
  end

  def check_enabled
    return if IdentityConfig.store.saml_metadata_import_enabled

    render file: 'public/404.html', status: :not_found, layout: false
  end

  # Only for a new app that uses SAML. The issuer of an existing app can't change.
  def check_setup
    protocol = policy_scope(WizardStep).find_or_initialize_by(step_name: step)
    return if protocol.saml? && !protocol.existing_service_provider?

    redirect_to service_config_wizard_path(step)
  end
end
