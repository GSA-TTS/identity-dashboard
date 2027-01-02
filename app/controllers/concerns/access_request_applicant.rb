# Remembers who just signed in with Login.gov but has no account in the Portal, so that they can ask
# for access. They aren't signed in to the Portal, and can only see and send their own request.
module AccessRequestApplicant
  extend ActiveSupport::Concern

  APPLICANT_SESSION_LENGTH = 1.hour
  # The session is a cookie, which has little room
  MAX_EMAILS = 10

  included do
    helper_method :applicant_emails
  end

  private

  # @param user [User, nil] their account, if they have one that can't do anything yet. Then that's
  #   the one to ask access for, because signing in finds it by any of their addresses.
  def remember_applicant(omniauth_info, user)
    return unless AccessRequest.enabled?

    emails = [omniauth_info['email'], *omniauth_info['all_emails']]
    emails = [user.email] if user
    emails = emails.compact.map(&:downcase).uniq
    session[:access_request_applicant] = {
      'emails' => emails.first(MAX_EMAILS),
      'expires_at' => APPLICANT_SESSION_LENGTH.from_now.to_i,
    }
  end

  def forget_applicant
    session.delete(:access_request_applicant)
  end

  # @return [Array<String>] the addresses Login.gov verified for this person
  def applicant_emails
    applicant = session[:access_request_applicant]
    return [] unless AccessRequest.enabled? && applicant
    return [] if applicant['expires_at'] < Time.current.to_i

    applicant['emails']
  end

  # Their latest request, or a new one
  def applicant_access_request
    return if applicant_emails.empty?

    latest = AccessRequest.where(email: applicant_emails).order(:id).last
    # Someone who was approved and later removed has to ask again
    return latest if latest && !(latest.approved? && latest.user.nil?)

    AccessRequest.new(email: applicant_emails.first)
  end
end
