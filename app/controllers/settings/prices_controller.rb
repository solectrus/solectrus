class Settings::PricesController < ApplicationController
  include SettingsNavigation
  include FormPageResponse

  before_action :admin_required!

  before_action :load_price, only: %i[edit update destroy]
  before_action :new_price, only: %i[new create]

  def index
    unless name.in?(Price.names.keys)
      redirect_to settings_prices_path(name: Price.names.keys.first)
      return
    end

    @prices = Price.list_for(name)
  end

  def new
  end

  def edit
  end

  def create = respond_to_save(@price, @price.save)

  # A saved price is the admin's, also one that an AI client wrote. The name
  # stays as created: the summaries and the sessions hold the energy and the
  # cost per tariff.
  def update = respond_to_save(@price, @price.update(permitted_params.except(:name).merge(origin: :user)))

  def destroy
    @price.destroy!
    respond_with_list(notice: t('crud.deleted'))
  end

  private

  def list_stream
    turbo_stream.update('list', Price::List::Component.new(prices: Price.list_for(name), name:))
  end

  def default_list_path
    settings_prices_path(name:)
  end

  helper_method def title
    Price.human_enum_name(:name, name)
  end

  def permitted_params
    params.expect(
      price: [
        :name,
        :starts_at,
        :amount_per_kwh,
        :amount_per_month,
        :reduction_per_year,
        :spot_factor,
        :spot_surcharge,
        :spot_sensor,
        :kind,
        :note,
        :tier_count,
        :tier_schedule,
        :extra_holidays,
        { tier_amounts: [], tier_labels: [], known_holidays: [] },
      ],
    )
  end

  helper_method def name
    params[:name] || @price&.name
  end

  def load_price
    @price = Price.find(params.expect(:id))
  end

  def new_price
    @price = Price.new(permitted_params)
  end
end
