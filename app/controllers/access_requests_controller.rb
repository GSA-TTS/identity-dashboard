# Where Login.gov staff review requests for access from state and local governments
class AccessRequestsController < AuthenticatedController
  include ModelChanges

  before_action -> { authorize AccessRequest }, only: %i[index show]
  before_action -> { authorize AccessRequest, :decide? }, only: %i[ask approve decline]
  before_action :load_access_request, except: :index
  after_action :verify_authorized
  after_action :verify_policy_scoped

  rescue_from ActiveRecord::RecordNotFound do
    render file: 'public/404.html', status: :not_found, layout: false
  end

  rescue_from AccessRequest::AlreadyDecided do
    flash[:error] = t('access_requests.review.already_decided')
    redirect_to access_request_path(@access_request)
  end

  def index
    requests = policy_scope(AccessRequest).includes(:reviewer)
    @undecided_requests = requests.undecided.order(:created_at)
    @decided_requests = requests.where.not(decided_at: nil).order(decided_at: :desc).limit(100)
  end

  def show; end

  def ask
    respond_to_review(
      @access_request.ask(question: review_params[:question], reviewer: current_user),
      :question_asked,
    )
  end

  def approve
    approved = @access_request.approve(
      verification: review_params[:verification], reviewer: current_user,
    )
    log.user_created(changes: changes_to_log(@access_request.user)) if approved && new_user?
    respond_to_review(approved, :approved)
  end

  def decline
    respond_to_review(
      @access_request.decline(
        decline_reason: review_params[:decline_reason], reviewer: current_user,
      ),
      :declined,
    )
  end

  private

  def load_access_request
    @access_request = policy_scope(AccessRequest).find(params[:id])
  end

  def review_params
    params.require(:access_request).permit(:question, :verification, :decline_reason)
  end

  def new_user?
    @access_request.user.previously_new_record?
  end

  def respond_to_review(saved, email)
    return render_errors unless saved

    AccessRequestMailer.public_send(email, @access_request).deliver_later
    flash[:success] = t("access_requests.review.#{email}", email: @access_request.email)
    redirect_to access_requests_path
  end

  # Shows the request as it still is, with what was typed
  def render_errors
    @access_request.status = @access_request.status_was
    render :show, status: :unprocessable_content
  end
end
