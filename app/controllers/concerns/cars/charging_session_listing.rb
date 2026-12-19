# The list of the charging sessions, with its pages and its refresh after a
# save (see Cars::ChargingSessionsController). The controller gives
# `car_selection`, `timeframe`, `kind`, `review_only?`, `sheet_page?` (see
# SheetPage) and `charging_page_path`, the list of a kind.
module Cars::ChargingSessionListing
  extend ActiveSupport::Concern
  include Pagy::Method

  private

  # The sessions of the list. The admin also sees the sessions to review
  # (see ChargingSession.listed), or them alone. A visitor sees no session of
  # the days that only the admin sees (see Car::AdminOnlyDays).
  def listed_sessions
    ChargingSession.list_for(listed_kind, timeframe:, filter: car_selection.filter, open: admin?, review: review_only?, public_only: !admin?).includes(:car)
  end

  # The list with its first page. Its next pages load from the list of the
  # sessions, without the query of the page.
  def charging_list_component
    pagy, sessions =
      pagy(
        :countless,
        listed_sessions,
        request: { base_url: request.base_url, path: charging_page_path(kind), params: {} },
      )
    mark_ongoing(sessions)

    ChargingSession::List::Component.new(
      charging_sessions: sessions,
      pagy:,
      kind: listed_kind,
      timeframe:,
      selection: car_selection,
      filter: charging_filter,
      map_path: (charging_map_path if listed_kind == 'offsite' && admin?),
      review: review_switch,
      add: (add_entry unless sheet_page?),
      sheet: sheet_page?,
      **row_options,
    )
  end

  # What the rows show, the same on each page of the list (see
  # ChargingSession::Row::Component). The filter names the car or the guest of
  # the list already, unless it has no choice of the car. The sessions to
  # review of a car also hold sessions that are not assigned, so each row says
  # whose session it is.
  def row_options
    { mixed: listed_kind.nil?, show_car: car_selection.filter.nil? || review_only? || !car_choice? }
  end

  # Whether the filter has the choice of the car (see
  # ChargingSession::Filter::Component#cars?). A timeframe with one car in use
  # has none without a guest session, also with this car in the address.
  def car_choice? = car_selection.offered.many? || car_selection.guest_offered?

  # The switch of the sessions to review of the admin, while the list has
  # some, or nil
  def review_switch
    count = review_count(listed_kind)
    return unless count.positive? || review_only?

    ChargingSession::List::Component::ReviewSwitch.new(number: count, on: review_only?, href: review_only? ? charging_page_path(kind, review: false) : review_path)
  end

  # The number of the sessions to review of a kind, which only the admin sees
  def review_count(kind)
    admin? ? ChargingSession.review_count(kind, timeframe:, filter: car_selection.filter) : 0
  end

  # The list of the sessions to review. Where no car narrows them, it is the
  # list of "all" (see ChargingSession.review_by_car?).
  def review_path
    car = car_selection.to_param if ChargingSession.review_by_car?(listed_kind)
    charging_page_path(listed_kind, car:, review: true)
  end

  # Only a list up to now can hold an ongoing session
  def mark_ongoing(sessions)
    ChargingSession.mark_ongoing(sessions) unless timeframe.past?
  end

  # The kinds of the list. A guest charges at the wallbox alone (see
  # ChargingSession#guest_without_car).
  def listed_kinds
    car_selection.guest? ? ChargingSession.listed_kinds & ['wallbox'] : ChargingSession.listed_kinds
  end

  # The kind of the sessions in the list, nil for each kind. With one kind
  # alone, the list without a kind in its address is the list of this kind.
  def listed_kind = kind || (listed_kinds.first if listed_kinds.one?)

  # The filter of the list: the car and the kind (see
  # ChargingSession::Filter::Component). Another kind starts without the
  # sessions to review alone.
  def charging_filter
    kinds = ChargingSession.listed_kinds

    ChargingSession::Filter::Component.new(
      selection: car_selection,
      kinds:,
      kind: listed_kind,
      review_counts: kinds.index_with { review_count(it) },
      car_path: ->(car) { charging_page_path(kind, car:, review: review_only? && review_for?(car)) },
      kind_path: ->(kind) { charging_page_path(kind, review: false) },
      replace: !sheet_page?,
    )
  end

  # Whether the sessions to review alone stay with the choice of a car. Where
  # a car does not narrow them, the list goes to "all" (see #review_of_all? of
  # the controller), so the choice shows each session of the car instead. The
  # guest has the wallbox sessions alone, which no guest narrows.
  def review_for?(car)
    car.nil? || (car != CarSelection::GUEST && ChargingSession.review_by_car?(listed_kind))
  end

  # The map of the offsite sessions over their list
  def charging_map_path = cars_charging_session_map_path(timeframe: timeframe.to_param, car: car_selection.to_param)
end
