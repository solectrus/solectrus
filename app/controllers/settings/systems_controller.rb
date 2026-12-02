class Settings::SystemsController < ApplicationController
  include SettingsNavigation

  before_action :admin_required!

  def edit
    # Without a summary, the rate is nil
    @summary_completion_rate = Summary.fresh_percentage(Timeframe.all) if Summary.exists?
  end

  private

  helper_method def title
    t('settings.system.name')
  end
end
