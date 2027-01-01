module Teams
  # A published version, as the JSON that people's phones get.
  class HostedFormVersionsController < HostedFormsBaseController
    before_action :load_hosted_form
    before_action :authorize_view

    def show
      version = @hosted_form.published_versions.find_by(number: params[:number].to_i)
      return render_not_found if version.nil?

      send_data(
        version.definition,
        type: 'application/json',
        filename: "#{@hosted_form.name.parameterize}-#{version.number}.json",
      )
    end
  end
end
