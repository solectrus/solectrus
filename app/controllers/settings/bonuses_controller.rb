# The bonuses of the electricity supplier (see Bonus): an amount for a period of
# a consumer or of the contract. The page stands below the tariffs. Its form
# opens in the modal on the desktop and on a page of its own on a phone (see
# FormPageResponse). A filter of a car, of the kinds and of a range of dates
# narrows the list (see Bonus::Filter).
class Settings::BonusesController < ApplicationController
  include SettingsNavigation
  include FormPageResponse
  include FilteredList

  filters_with Bonus::Filter

  before_action :admin_required!
  before_action :load_bonus, only: %i[edit update destroy]
  before_action :new_bonus, only: %i[new create]

  helper_method :list_component, :title

  def index
  end

  def new
  end

  def edit
  end

  def create = respond_to_save(@bonus, @bonus.save)

  # A saved bonus is the admin's, also one that an AI client wrote
  def update = respond_to_save(@bonus, @bonus.update(permitted_params.merge(origin: :user)))

  def destroy
    @bonus.destroy!
    respond_with_list(notice: t('crud.deleted'))
  end

  private

  def title = t('settings.bonuses.name')

  # Refresh the list straight from the mutating request, with the filter of
  # the list that opened the form
  def list_stream = turbo_stream.update('list', list_component)

  def list_component
    Bonus::List::Component.new(bonuses: filter.apply(Bonus.includes(:car).ordered), car_column: Car.configured.many?, filter:)
  end

  def filter_context = { cars: Car.configured }

  def permitted_params
    params.expect(bonus: %i[assignment period_start period_end amount note])
  end

  def load_bonus
    @bonus = Bonus.find(params.expect(:id))
  end

  def new_bonus
    @bonus = Bonus.new(new_bonus_attributes)
    @bonus.assign_attributes(permitted_params) if params[:bonus]
  end

  # A bonus comes with the bill of the month before. The filter can name its car
  # or its kind.
  def new_bonus_attributes
    period_start = Date.current.prev_month.beginning_of_month
    assignment = new_assignment
    months = assignment == 'contract' ? Bonus::CONTRACT_MONTHS : Bonus::CONSUMER_MONTHS
    { period_start:, period_end: period_start.next_month(months).prev_day, assignment: }
  end

  def new_assignment
    return "car_#{filter.car.id}" if filter.car

    Bonus.assignments_by_category[filter.category]&.first || 'contract'
  end
end
