module AccessRequestHelper # :nodoc:
  def access_request_usual_wait
    wait = IdentityConfig.store.access_request_usual_wait
    t('access_requests.usual_wait', wait:) if wait.present?
  end
end
