# Preview the notices at /rails/mailers/access_request_mailer
class AccessRequestMailerPreview < ActionMailer::Preview
  %i[received question_asked approved declined].each do |notice|
    define_method(notice) { AccessRequestMailer.public_send(notice, access_request) }
  end

  private

  def access_request
    AccessRequest.new(
      email: 'clerk@springfield.example.org',
      government_name: 'City of Springfield',
      question: 'Which department is this for?',
      decline_reason: 'We could not reach your office to check the request.',
    )
  end
end
