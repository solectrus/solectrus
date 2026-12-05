# The entry page of the settings on a phone: a list of the settings sections,
# each opening its own page. The desktop reaches the sections through the
# column at the side and links straight to the first one.
class Settings::OverviewsController < ApplicationController
  include SettingsNavigation

  # The page lists the sections itself
  layout 'application'

  before_action :admin_required!

  def show
  end

  private

  helper_method def title
    t('layout.settings')
  end
end
