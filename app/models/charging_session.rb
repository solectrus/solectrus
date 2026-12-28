# == Schema Information
#
# Table name: charging_sessions
#
#  id                :bigint           not null, primary key
#  address           :string
#  address_not_found :boolean          default(FALSE), not null
#  assigned_manually :boolean          default(FALSE), not null
#  cost              :decimal(10, 2)
#  cost_grid         :decimal(10, 2)
#  dismissed         :boolean          default(FALSE), not null
#  ended_at          :datetime
#  guest             :boolean          default(FALSE), not null
#  kind              :string           not null
#  kwh               :decimal(10, 3)
#  kwh_grid          :decimal(10, 3)
#  kwh_grid_tiers    :jsonb            not null
#  kwh_tiers         :jsonb            not null
#  latitude          :float
#  longitude         :float
#  note              :text
#  origin            :string           not null
#  power_type        :string
#  provider          :string
#  soc_from          :decimal(4, 1)
#  soc_to            :decimal(4, 1)
#  started_at        :datetime         not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  car_id            :integer
#  evse_id           :string
#
# Indexes
#
#  index_charging_sessions_on_car_id_and_started_at  (car_id,started_at)
#  index_charging_sessions_on_kind_and_started_at    (kind,started_at)
#  index_charging_sessions_on_wallbox_start          (started_at) UNIQUE WHERE (((kind)::text = 'wallbox'::text) AND ((origin)::text = 'detection'::text))
#
# Foreign Keys
#
#  charging_sessions_car_id_fkey  (car_id => cars.id)
#
# A charge of a car. The kind says where the energy flowed, and the origin
# says who made the row: the detection (see ChargingSession::Detection), the
# user, or an AI client over MCP. A proposal that the user accepts keeps its
# origin. An AI client that enters or changes a session marks it as its own,
# until the user saves it in the form.
#
# A wallbox session is in one of three states: it belongs to a car, it is a
# guest charge, or it is not assigned yet. Only a session of a car counts for
# a car. A guest charge is a decision of the user, and "not assigned" is an
# open task.
#
# `assigned_manually` marks a state that the user chose. A new build of the
# detection never changes it (see ChargingSession::Detection::Persistence).
# The user enters each offsite session, so the user also chose its car.
#
# An offsite session without the mark is a proposal: the daily build found a
# charge away from the wallbox (see ChargingSession::OffsiteDetection). The
# user accepts it with a save, which sets the mark, or dismisses it. A
# dismissed proposal keeps its row with the mark, so the next build does not
# make it again. Only the effective sessions count (see .effective).
class ChargingSession < ApplicationRecord
  include ChargingSession::EnteredTime
  include ChargingSession::Holder
  include ChargingSession::Location
  include ChargingSession::Ongoing
  include ChargingSession::Overlap
  include ChargingSession::Proposal
  include ChargingSession::Repricing
  include ChargingSession::Review
  include ChargingSession::StateOfCharge

  enum :kind, wallbox: 'wallbox', offsite: 'offsite'
  enum :origin, { detection: 'detection', user: 'user', mcp: 'mcp' }, prefix: true
  enum :power_type, { ac: 'ac', dc: 'dc' }, prefix: true

  # The ID of a charge point as the station shows it. The format of ISO 15118
  # (DE*ABC*E123456) is too strict: older stations show other IDs, for
  # example +49*810*000*438, so only the characters and the length of OCPI
  # count.
  EVSE_ID_FORMAT = /\A[A-Z0-9*+-]{1,48}\z/
  private_constant :EVSE_ID_FORMAT

  # The sessions of one kind and one holder in the order of time, the window
  # of a charge over midnight (see .with_continued). The id keeps two
  # sessions with the same start apart, else the count of .joined gives both
  # the same charge.
  HOLDER_WINDOW = '(PARTITION BY kind, car_id, guest ORDER BY started_at, id)'.freeze
  private_constant :HOLDER_WINDOW

  # Whether a session continues the session before it (see .with_continued).
  # The gap and the bucket are binds in seconds. A detected session stores
  # the readings at its edges, each within a bucket of the detection (see
  # ChargingSession::Detection::Edges). So the gap counts from the end of the
  # bucket of the end to the start of the bucket of the start, like the gap
  # of the detection.
  CONTINUED_SQL = <<~SQL.squish.freeze
    COALESCE(
      kind = 'wallbox'
      AND FLOOR(EXTRACT(EPOCH FROM started_at) / :bucket) * :bucket - CEIL(EXTRACT(EPOCH FROM LAG(ended_at) OVER #{HOLDER_WINDOW}) / :bucket) * :bucket <= :gap
      AND local_date > LAG(local_date) OVER #{HOLDER_WINDOW}, FALSE
    ) AS continued
  SQL
  private_constant :CONTINUED_SQL

  # The number of the charge of each session of a holder (see .joined)
  CHARGE_NUMBER_SQL = "COUNT(*) FILTER (WHERE NOT continued) OVER #{HOLDER_WINDOW} AS charge_number".freeze
  private_constant :CHARGE_NUMBER_SQL

  # The columns of a charge (see .joined). A sum is missing when a part
  # misses it.
  CHARGE_COLUMNS = [
    '(ARRAY_AGG(id ORDER BY started_at))[1] AS id',
    'ARRAY_AGG(id ORDER BY started_at) AS part_ids',
    'kind',
    'car_id',
    'guest',
    '(ARRAY_AGG(origin ORDER BY started_at))[1] AS origin',
    *%w[assigned_manually dismissed address_not_found].map { "BOOL_OR(#{it}) AS #{it}" },
    'MIN(started_at) AS started_at',
    'MAX(ended_at) AS ended_at',
    # The state of charge at the start of the first part and at the end of
    # the last part
    '(ARRAY_AGG(soc_from ORDER BY started_at))[1] AS soc_from',
    '(ARRAY_AGG(soc_to ORDER BY started_at DESC))[1] AS soc_to',
    *%w[kwh kwh_grid cost cost_grid].map { "CASE WHEN COUNT(#{it}) = COUNT(*) THEN SUM(#{it}) END AS #{it}" },
    *%w[evse_id power_type provider address latitude longitude].map { "MIN(#{it}) AS #{it}" },
    "STRING_AGG(note, E'\\n' ORDER BY started_at) AS note",
    'MIN(created_at) AS created_at',
    'MAX(updated_at) AS updated_at',
  ].map { Arel.sql(it) }.freeze
  private_constant :CHARGE_COLUMNS

  belongs_to :car, optional: true

  normalizes :evse_id, with: -> { it.strip.upcase.presence }
  normalizes :address, with: -> { it.strip.presence }

  validates :kind, presence: true
  validates :started_at, presence: true
  # A save through the model is a choice of the user, so it accepts a
  # proposal and needs its energy and its cost. Only a dismissed proposal
  # can be without them. A blank value gets one message, from the presence
  # alone.
  validates :kwh, presence: true, numericality: { greater_than: 0, allow_nil: true }, unless: :dismissed?
  validates :cost,
            presence: true,
            numericality: { greater_than_or_equal_to: 0, allow_nil: true },
            if: -> { offsite? && !dismissed? }
  validates :car, presence: true, if: :offsite?
  validates :ended_at, presence: true, if: :wallbox?
  validates :evse_id, format: { with: EVSE_ID_FORMAT }, allow_nil: true
  validate :guest_without_car
  validate :car_active, if: -> { car && changed.intersect?(%w[car_id started_at ended_at]) }

  # The detection writes with an upsert, which skips the callbacks. So a save
  # through the model that chooses the state is a choice of the user: an
  # offsite session, a guest mark, or a change of the car or the guest mark.
  before_save -> { self.assigned_manually = true },
              if: -> { offsite? || guest? || (persisted? && (will_save_change_to_car_id? || will_save_change_to_guest?)) }

  # The detection writes each wallbox session again, so only an offsite
  # session can go. The detection removes a wallbox session with a delete,
  # which skips this.
  before_destroy { throw(:abort) if wallbox? }

  # The sessions that start on the given local dates, whose end can be open
  scope :on_dates, ->(dates) { where(started_at: dates.begin.beginning_of_day..dates.end&.end_of_day) }
  scope :unassigned, -> { wallbox.where(car_id: nil, guest: false) }
  scope :in_timeframe, ->(timeframe) { timeframe.all? ? all : where(started_at: timeframe.beginning..timeframe.ending) }

  # The sessions with a holder: a car or a guest
  scope :assigned, -> { where.not(car_id: nil).or(where(guest: true)) }

  # The sessions of the cars and, with `guest`, the guest sessions
  scope :of_cars, ->(cars, guest: false) { guest ? where(car: cars).or(wallbox.where(car_id: nil, guest: true)) : where(car: cars) }

  # The sessions of the list of a kind, or of each kind with nil. The filter
  # is a car id or :guest, nil for "all" (see CarSelection#filter). The list
  # holds the sessions that count, like the numbers of the car page. `open`
  # adds the sessions to review of the admin, and `review` lists them alone
  # (see ChargingSession::Review). The filter applies to them too, so a car has no
  # session that is not assigned. The list never shows a dismissed proposal.
  # `public_only` leaves out the sessions of the days that only the admin
  # sees (see Car::AdminOnlyDays).
  scope :listed,
        lambda { |kind, timeframe: nil, filter: nil, open: false, review: false, public_only: false|
          scope = where(kind: kind || kinds.keys, dismissed: false)
          scope = scope.where(started_at: ...Car::AdminOnlyDays.beginning) if public_only
          scope = scope.in_timeframe(timeframe) if timeframe
          next scope.merge(to_review(kind, filter)) if review

          scope = scope.effective.assigned unless open
          case filter
          when :guest then scope.where(guest: true)
          when Integer then scope.where(car_id: filter)
          else scope
          end
        }

  # The list of the charges of a kind, or of each kind with nil (see .joined),
  # newest first
  scope :list_for, ->(kind, timeframe: nil, filter: nil, open: false, review: false, public_only: false) { listed(kind, timeframe:, filter:, open:, review:, public_only:).joined.order(started_at: :desc) }

  # The kinds that the list offers. Without a wallbox, the wallbox sessions
  # of an earlier wallbox stay as history, so their list stays too.
  def self.listed_kinds
    kinds.keys.select { it != 'wallbox' || Sensor::Config.exists?(:wallbox_power) || wallbox.exists? }
  end

  # The Sums of the sessions of the scope
  def self.sums
    ChargingSession::Sums.from_row(with_continued.pick(*ChargingSession::Sums.sql))
  end

  # { [car id, guest, local date, kind] => Sums } of the sessions of the
  # scope. The local date is the same day as #date. The rows grow with the
  # days, not with the sessions.
  def self.daily_sums
    columns = [:car_id, :guest, Arel.sql('local_date'), :kind]

    with_continued.group(*columns).pluck(*columns, *ChargingSession::Sums.sql).to_h do |row|
      [row.first(columns.size), ChargingSession::Sums.from_row(row.drop(columns.size))]
    end
  end

  # [local date, kWh] of the day with the most energy of the scope, nil
  # without a session
  def self.max_daily_kwh
    group(local_date_sql).order(Arel.sql('SUM(kwh) DESC NULLS LAST')).pick(local_date_sql, Arel.sql('SUM(kwh)'))
  end

  # The detection cuts a charge over midnight into one session for each day
  # (see ChargingSession::Detection). The user sees one charge, so the list
  # joins these sessions again, and a count counts the charge once.
  #
  # A session continues the session before it when both have the same kind
  # and holder, it starts on another day, and the gap between them does not
  # end a period of the detection (see ChargingSession::Detection::Periods).
  # Only the sessions of the scope count, so a charge at the edge of a
  # timeframe shows its part in the timeframe.
  #
  # The sessions of the scope with the column `continued`: whether a session
  # continues the session before it, and the column `local_date`: the local
  # date of its start
  def self.with_continued
    dated = select(arel_table[Arel.star], local_date_sql.as('local_date'))
    continued = unscoped.from(dated, table_name).select(
      "#{table_name}.*",
      sanitize_sql_array([CONTINUED_SQL, { gap: Car::Rules::MAX_SESSION_GAP.to_i, bucket: ChargingSession::Detection::Periods::BUCKET.to_i }]),
    )

    unscoped.from(continued, table_name)
  end

  # The charges of the scope: the sessions of a charge joined into one
  # record with the id of its first session. `part_ids` gives the sessions
  # in the order of time. A sum is missing when a part misses it, like the
  # cost on a day without a price. Only a wallbox session continues another
  # one, so the columns of an offsite session have one value each.
  def self.joined
    numbered = unscoped.from(with_continued, table_name).select("#{table_name}.*", Arel.sql(CHARGE_NUMBER_SQL))
    charges = unscoped.from(numbered, table_name).select(*CHARGE_COLUMNS).group(:kind, :car_id, :guest, :charge_number)

    unscoped.from(charges, table_name)
  end

  # The local date of the start in SQL
  def self.local_date_sql
    Arel.sql("(started_at AT TIME ZONE 'UTC' AT TIME ZONE #{connection.quote(Time.zone.tzinfo.name)})::date")
  end
  private_class_method :local_date_sql

  # The charge of this session (see .joined)
  def charge
    self.class.where(kind:, car_id:, guest:).joined.find_by!('? = ANY(part_ids)', id)
  end

  # Changes each session of a charge (see .joined) with the attributes. The
  # head of the charge keeps the note, so the joined note does not repeat
  # it. The errors of a part become the errors of the charge.
  def update_parts(attributes) # rubocop:disable Naming/PredicateMethod
    assign_attributes(attributes)
    parts = self.class.where(id: part_ids).order(:started_at).to_a

    self.class.transaction do
      parts.each_with_index do |part, index|
        part_attributes = index.zero? || !attributes.key?(:note) ? attributes : attributes.merge(note: nil)
        next if part.update(part_attributes)

        errors.merge!(part.errors)
        raise ActiveRecord::Rollback
      end
    end

    errors.empty?
  end

  # A session belongs to the local date of its start, so a charge at 23:30
  # stays on the day of the distance beside it.
  def date = started_at.in_time_zone.to_date

  # The PV share of the energy. An offsite session and a session without the
  # power splitter have none.
  def kwh_pv
    return 0 if offsite?

    kwh - kwh_grid if kwh_grid
  end

  # The PV share in whole percent, nil without the power splitter
  def pv_percent
    share = kwh_pv
    (share * 100 / kwh).round if share && kwh&.positive?
  end

  private

  def guest_without_car
    return unless guest?

    errors.add(:guest, :wallbox_only) unless wallbox?
    errors.add(:guest, :without_car) if car_id
  end

  # The period of a car limits the cars that can get a session: the session
  # starts and ends in it
  def car_active
    return if started_at.nil? || [started_at, ended_at].compact.all? { car.period_times.cover?(it) }

    errors.add(:car_id, :inactive)
  end
end
