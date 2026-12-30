module McpServer
  module Tools
    # Electricity tariff and feed-in compensation, as configured in SOLECTRUS.
    # Prices are time-dependent (each entry is valid from its starts_at date),
    # so both the value effective on a given date and the full change history
    # are returned.
    class Prices < Base
      tool_name 'get_prices'
      title 'Get electricity and feed-in prices'
      description <<~TEXT.strip
        The configured electricity tariff (grid import price) and feed-in
        compensation (export price). Prices are time-dependent: each entry is
        valid from its `starts_at` date onwards. Returns, per price type, the
        value effective on `date` plus its change history.

        `effective` is the price valid ON `date` — a past `date` yields a
        historical tariff, not today's, so read it together with the `date`
        echoed at the top level. It is always derived from the FULL history,
        independent of `limit`, which caps only the returned lists so an
        unbounded one is never dumped unless asked for, and null where the
        history begins after `date`.

        `history` covers the changes UP TO `date`, so the entry `effective` was
        read from is always in it — the newest one under the default
        order="desc". A change AFTER `date` is not history yet. For a past
        `date`, the changes up to today are listed under `later`, oldest first:
        the newest of them is the tariff of today. A change after today is
        scheduled and listed under `upcoming`, oldest first. Each field is
        absent when empty. Never quote an `upcoming` value as the current
        price. Each entry carries its `id` and its `origin` (`user` = the
        admin, `mcp` = an AI agent).

        Every rate is per kWh in the system currency (see get_system_info).

        An electricity tariff can also carry a monthly base fee for the grid
        connection: `base_fee_per_month` in the history, and
        `effective_base_fee_per_month` beside `effective`. Both are absent
        where the tariff has none. The fee is part of the grid costs and is
        prorated by day, so a get_totals figure already contains it.

        A tariff with price tiers (like HT/NT) lists them in `tiers` and
        `effective_tiers`: `value`, `label`, and from tier 2 on `windows`
        (`days`: weekday = Mon-Fri, saturday, sunday = Sunday or a day of
        `holidays`; local `from`/`to`; optional `months`). Tier 1 is the rest
        of the day and the rate of `effective` and `value`. get_totals prices
        each kWh at its tier. `holidays`: MM-DD, easter+N, repentance (Wed
        before Nov 23). `seasons`: other `values` per tier in some `months`
        (null = as the tier). `effective*` use the month of `date`.

        `grid_fee` is an optional layer of tiers on the electricity price,
        like the time-variable grid fee of §14a EnWG module 3. Its tier 1 is
        the standard grid fee, which the electricity price holds already, so
        it is never added on top. Each other tier changes the electricity
        price by its difference to tier 1, a cheap tier lowers it. get_totals
        contains these differences. Without an entry, the electricity price
        stands alone. `reduction_per_year` of an entry is the flat reduction
        of module 1: it lowers the base fee of each day, and get_totals
        contains it. Such an entry can have no `value`.

        `dynamic: true`: no `value`, rate per quarter hour = `price_sensor`
        (get_series) x `spot_factor` + `spot_surcharge`; `effective` null.
      TEXT
      input_schema(
        properties: {
          date: {
            type: 'string',
            format: 'date',
            description:
              'ISO 8601 date selecting the effective price, e.g. "2026-06-21". Defaults to today.',
          },
          sort: {
            type: 'string',
            enum: %w[date value],
            default: 'date',
            description: 'Sort the history by "date" or "value".',
          },
          order: {
            type: 'string',
            enum: %w[desc asc],
            default: 'desc',
            description: '"desc" = newest/highest first, "asc" = oldest/lowest first.',
          },
          limit: {
            type: 'integer',
            minimum: 1,
            maximum: 100,
            default: 10,
            description: 'Max history entries per price type.',
          },
        },
      )
      read_only idempotent: false

      def self.perform(date: nil, sort: 'date', order: 'desc', limit: 10, **)
        on = parse_date(date) || Date.current
        currency = Rails.configuration.x.currency
        capped = limit.to_i.clamp(1, 100)

        prices =
          Price.names.keys.map do |name|
            # The changes in effect up to `on`, capped by `limit`.
            #
            # Bounded by `on` rather than by the newest entry, because the two
            # disagree the moment a price change is scheduled ahead or a past
            # date is asked about: date=2023-06-15 with limit=2 used to answer
            # effective 0.4451 next to a history of 2026 and 2025, in which that
            # value did not appear at all. Capping at `on` is what makes the list
            # explain the number above it.
            #
            # The cap applies from the `on` end regardless of `order`, so the
            # entry `effective` came from survives even a limit of 1: `order`
            # decides how the kept entries are presented, not which ones are
            # kept.
            records = Price.where(name:).in_force_on(on).limit(capped).to_a

            # Newest first, so the first record is the tariff in force on `date`
            # - one query answers the history and the effective values alike. It
            # carries both halves of the tariff, the rate per kWh and the base
            # fee.
            effective = records.first

            {
              name:,
              # Named for the value it describes, not for the object it sits
              # in: `effective` is a rate per kWh, while the base fee beside it
              # is an amount per month. A bare `unit` here claimed to cover
              # both.
              unit_per_kwh: "#{currency}/kWh",
              # Named for what it is - the price valid on `date` - rather than
              # "current", which claimed today's tariff even when `date` asked
              # about 2023.
              effective:
                Precision.round(effective&.amounts_in(on.month)&.first, :money_per_kwh),
              **base_fee_of(effective, key: :effective_base_fee_per_month),
              **reduction_of(effective, key: :effective_reduction_per_year),
              **price_sensor_of(effective, key: :effective_price_sensor),
              **tiers_of(effective, prefix: 'effective_', month: on.month),
              history: sort_history(records.map { serialize(it) }, sort:, order:),
              **changes_after(name, on:, limit: capped),
            }
          end

        { date: on.iso8601, currency:, sort:, order:, limit: capped, prices: }
      end

      # The changes after `on`, in fields of their own rather than as a flag
      # inside the history: a scheduled tariff sitting in a list called
      # "history" reads as the current one. `later` holds the changes in force
      # by today, so a past `date` still shows that its tariff changed since.
      # `upcoming` holds the ones after today, which are scheduled. One field
      # for both made the tariff of today look like a future one, and a client
      # concluded that the old price still holds.
      def self.changes_after(name, on:, limit:)
        today = Date.current

        {
          later: changes_in(name, (on + 1)..today, limit:),
          upcoming: changes_in(name, ([on, today].max + 1).., limit:),
        }.compact_blank
      end
      private_class_method :changes_after

      def self.changes_in(name, dates, limit:)
        Price.where(name:, starts_at: dates).order(starts_at: :asc).limit(limit).map { serialize(it) }
      end
      private_class_method :changes_in

      def self.sort_history(entries, sort:, order:)
        by_value = sort.to_s == 'value'
        # Sort by value with the date as a stable tie-breaker; otherwise by date.
        sorted =
          if by_value
            entries.sort_by { |entry| [entry[:value] || 0, entry[:starts_at]] }
          else
            entries.sort_by { |entry| entry[:starts_at] }
          end
        sorted = sorted.reverse unless order.to_s == 'asc'

        # A dynamic entry has no value and sorts after the fixed ones, in
        # either order
        by_value ? sorted.partition { it[:value] }.flatten(1) : sorted
      end
      private_class_method :sort_history

      # A price as get_prices lists it
      def self.serialize(price)
        {
          id: price.id,
          starts_at: price.starts_at&.iso8601,
          value: Precision.round(price.amount_per_kwh, :money_per_kwh),
          **base_fee_of(price),
          **reduction_of(price),
          **dynamic_of(price),
          **tiers_of(price),
          note: price.note,
          origin: price.origin,
        }
      end

      # The fee is left out where a tariff has none, and it only ever appears
      # on electricity: the fee buys the grid connection, so the feed-in tariff
      # cannot carry one. Price enforces that rule, so the tool only omits an
      # absent value.
      def self.base_fee_of(price, key: :base_fee_per_month)
        amount = price&.amount_per_month
        return {} unless amount

        { key => Precision.round(amount, :money) }
      end
      private_class_method :base_fee_of

      # The flat reduction of the grid fee, left out where an entry has none
      def self.reduction_of(price, key: :reduction_per_year)
        amount = price&.reduction_per_year
        amount ? { key => Precision.round(amount, :money) } : {}
      end
      private_class_method :reduction_of

      # A dynamic price with its sensor and the terms of its rate (see
      # PriceDynamic), left out for a fixed price
      def self.dynamic_of(price)
        return {} unless price.dynamic?

        {
          dynamic: true,
          **price_sensor_of(price),
          spot_factor: price.spot_factor.to_f,
          spot_surcharge: Precision.round(price.spot_surcharge, :money_per_kwh),
        }
      end
      private_class_method :dynamic_of

      # The sensor of the rates of a dynamic price, left out otherwise
      def self.price_sensor_of(price, key: :price_sensor)
        price&.dynamic? ? { key => price.price_sensor.to_s } : {}
      end
      private_class_method :price_sensor_of

      # The tiers of a tariff with more than one, left out otherwise. With a
      # month, the rates are the ones of that month, otherwise the history
      # lists the other rates of some months in `seasons`.
      def self.tiers_of(price, prefix: nil, month: nil)
        return {} unless price&.tiered?

        amounts = month ? price.amounts_in(month) : (1..price.tier_count).map { price.amount_of(it) }
        tiers =
          (1..price.tier_count).map do |tier|
            {
              tier:,
              value: Precision.round(amounts[tier - 1], :money_per_kwh),
              label: price.label_of(tier),
              windows: (price.windows_of(tier).map { window_of(it) } if tier > 1),
            }.compact
          end
        # An empty list of holidays stays in: it says that no other day
        # counts as a Sunday
        { "#{prefix}tiers": tiers, "#{prefix}holidays": price.holidays, **seasons_of(price, month) }
      end
      private_class_method :tiers_of

      def self.seasons_of(price, month)
        return {} if month || price.season_amounts.empty?

        seasons = price.seasons.map { |months, amounts| { months:, values: amounts.map { Precision.round(it, :money_per_kwh) } } }
        { seasons: }
      end
      private_class_method :seasons_of

      def self.window_of(window)
        { days: window.day_type, from: window.from_text, to: window.to_text, months: window.months.presence }.compact
      end
      private_class_method :window_of
    end
  end
end
