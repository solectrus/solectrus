# The menu item of HELIOS leads here. HeliosCheck asks HELIOS for its URL at
# the click, so the link needs no cache and is never stale.
#
# Without an answer of HELIOS, the click leads to its installation, unless
# the cache knows HELIOS: then HELIOS restarts, like for an update. The cache
# can hold "no HELIOS" for an hour, like after a start of the dashboard before
# HELIOS, so the click asks again.
#
# The installation counts where the click came from: the menu, or the hint on
# outdated images. Only a known campaign passes, any other counts as the menu.
class HeliosController < ApplicationController
  INSTALL_URLS = {
    de: 'https://solectrus.de/install/',
    en: 'https://solectrus.de/install/en/',
  }.freeze
  CAMPAIGNS = %w[main-nav outdated-stack].freeze
  private_constant :INSTALL_URLS, :CAMPAIGNS

  def show
    helios = HeliosCheck.version(cached: false) || HeliosCheck.available?
    target = helios ? HeliosCheck.browser_url(request) : install_url

    redirect_to target, allow_other_host: true
  end

  private

  def install_url
    SolectrusLink.url(
      INSTALL_URLS.fetch(I18n.locale, INSTALL_URLS[:en]),
      campaign:,
      content: 'helios',
    )
  end

  def campaign
    CAMPAIGNS.find { it == params[:campaign] } || 'main-nav'
  end
end
