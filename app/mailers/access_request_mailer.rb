# Tells someone who asked for access what happened to their request.
# It always goes to an address that Login.gov verified for them.
class AccessRequestMailer < ApplicationMailer
  include AccessRequestHelper

  def received(access_request)
    body = t('.body', government: access_request.government_name)
    notice(access_request, body, access_request_usual_wait)
  end

  def question_asked(access_request)
    notice(access_request, t('.body'), access_request.question, t('.next'))
  end

  def approved(access_request)
    notice(access_request, t('.body'), t('.next'))
  end

  def declined(access_request)
    notice(access_request, t('.body'), access_request.decline_reason, t('.next'))
  end

  private

  def notice(access_request, *paragraphs)
    @paragraphs = paragraphs.compact
    mail(to: access_request.email, subject: t('.subject', portal_label:), template_name: 'notice')
  end
end
