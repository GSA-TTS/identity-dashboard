# The message after an app is saved. A production app needs a deploy before a change is live.
module SavedAppNotice
  private

  def saved_app_notice(service_provider, key)
    notice = I18n.t("notices.#{key}", issuer: service_provider.issuer)
    return notice if !service_provider.prod_config? || service_provider.moved_to_prod?
    return notice + I18n.t('notices.production_not_live_html') if IdentityConfig.store.prod_like_env

    I18n.t('notices.sandbox_production_not_live_html')
  end
end
