module ApplicationHelper # :nodoc:
  include Chartkick::Helper

  # A link in the primary navigation. `section` is a pattern for pages that belong to the link's
  # section (so a configuration's page keeps "Configurations" marked as current).
  def navigation_link_to(text, route, icon: nil, section: nil, child: false)
    exact = current_page?(route)
    in_section = !exact && section.present? && request.path.match?(section)
    link_to(
      route,
      class: class_names(
        'account-nav__link',
        'account-nav__link--child': child,
        'account-nav__link--current': exact || in_section,
      ),
      aria: { current: (exact ? 'page' : ('true' if in_section)) },
    ) do
      safe_join([(render(NDS::IconComponent.new(icon:, size: 20)) if icon), text].compact)
    end
  end

  def portal_product_name
    IdentityConfig.store.prod_like_env ? 'Partner Portal Production' : 'Partner Portal Sandbox'
  end

  def page_heading(title)
    content_for(:title) { title }
    content_tag(:h1, title, class: 'portal-title')
  end

  # TODO: This should be removed in favor of having an error component for flash messages.
  # Don't use this.
  def wrap_in_p_tag(text, css_class: nil)
    content_tag(:p, text, class: css_class).html_safe # rubocop:disable Rails/OutputSafety
  end
end
