# Where someone without an account asks for access, and answers a question about their request.
# The form is on the "No account exists" page.
class AccessRequestSubmissionsController < ApplicationController
  include AccessRequestApplicant

  before_action :require_applicant

  def create
    return redirect_to users_none_path if applicant_access_request.persisted?

    @access_request = AccessRequest.new(access_request_params)
    if @access_request.save
      AccessRequestMailer.received(@access_request).deliver_later
      redirect_to users_none_path
    else
      render 'users/none', status: :unprocessable_content
    end
  rescue ActiveRecord::RecordNotUnique
    # The form was sent twice at the same moment. The first one counts.
    redirect_to users_none_path
  end

  def update
    @access_request = applicant_access_request
    return redirect_to users_none_path unless @access_request.persisted?

    answer = params.require(:access_request).permit(:answer)[:answer]
    return redirect_to users_none_path if @access_request.reply(answer:)

    render 'users/none', status: :unprocessable_content
  rescue AccessRequest::AlreadyDecided
    redirect_to users_none_path
  end

  private

  def require_applicant
    redirect_to users_none_path if applicant_emails.empty?
  end

  def access_request_params
    permitted = params.require(:access_request).permit(
      :email, :name, :job_title, :government_name, :state, :website, :project
    )
    # Only an address that Login.gov verified can get access
    permitted[:email] = applicant_emails.first unless applicant_emails.include?(permitted[:email])
    permitted
  end
end
