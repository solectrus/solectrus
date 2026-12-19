class ChargingSession::Rows::Component < ViewComponent::Base
  # Each page of the list loads into a Turbo frame of its own (see Ui::LazyRows)
  FRAME_PREFIX = 'sessions_page_'.freeze
  public_constant :FRAME_PREFIX

  # `previous_started_at`: see Timeframe::RowGroups. `mixed` and
  # `show_car`: see ChargingSession::Row::Component
  def initialize(sessions:, pagy:, timeframe:, mixed:, show_car:, previous_started_at: nil, frame: false) # rubocop:disable Metrics/ParameterLists
    super()
    @pagy = pagy
    @timeframe = timeframe
    @groups = Timeframe::RowGroups.new(sessions, timeframe:, previous_started_at:)
    @mixed = mixed
    @show_car = show_car
    @frame = frame
  end

  attr_reader :groups, :pagy, :mixed, :show_car, :frame

  # The list of the group alone, with the kind and the car filter of the list
  # A list of a day has its only group already, so its header has no link
  def group_path(group) = (timeframe_page.path(group.to_param) unless @timeframe.day?)

  private

  def timeframe_page = @timeframe_page ||= helpers.timeframe_page
end
