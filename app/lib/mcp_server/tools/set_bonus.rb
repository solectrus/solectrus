module McpServer
  module Tools
    # Adds or changes a bonus of the electricity supplier, as the admin does in
    # the settings (see Bonus). One document often lists a bonus for more than
    # one consumer, so the number of a document cannot find a bonus again. The
    # consumer and the period find it (see Recording). The tool deletes nothing.
    class SetBonus < Base
      extend Recording

      # The arguments that a call without `id` needs, because they find or add
      # the entry (see Recording#require_without_id)
      NEEDED = %i[category from to amount].freeze
      private_constant :NEEDED

      tool_name 'set_bonus'
      title 'Add or change a bonus of the electricity supplier'
      description <<~TEXT.strip
        Records a bonus that the electricity supplier credits, for example from
        a bill or a screenshot of its app: for smart charging of a car or of the
        home battery, for the heat pump, or for the contract, like one for new
        customers. It lowers the costs of this consumer, or the base fee.

        One call for each consumer: if a document splits its total by consumer,
        record the parts and never the total. A document has the amount, so
        never calculate it from kWh.

        `from` and `to` are the first and the last day that the bonus is for,
        not the day of its payment: a bonus for November is from the 1st to the
        30th. A month without a year is the last one that is over. A bonus for a
        consumer needs a period that is over. One for the contract can end in
        the future, mostly twelve months after the start of the contract: if the
        document does not say the period, ask.
      TEXT
      input_schema(
        properties: {
          category: {
            type: 'string',
            enum: Bonus.categories.keys,
            description: 'What the bonus is for. battery is the home battery, not the one of a car.',
          },
          car: {
            type: 'integer',
            minimum: 1,
            maximum: Sensor::Cars::MAX,
            description: 'The number of the car, as get_system_info lists it. Only for category car, and only needed with more than one car.',
          },
          from: {
            type: 'string',
            format: 'date',
            description: 'ISO 8601 date of the first day, e.g. "2026-11-01".',
          },
          to: {
            type: 'string',
            format: 'date',
            description: 'ISO 8601 date of the last day, e.g. "2026-11-30".',
          },
          amount: {
            type: 'number',
            description: 'The amount in the system currency, positive.',
          },
          note: Recording::NOTE_PROPERTY,
          id: Recording.id_property(*NEEDED),
        },
      )
      writes idempotent: true, destructive: true

      # What the tool records, for the instructions of the server
      def self.records = 'a bonus of the electricity supplier'

      def self.available? = write_enabled?

      # The arguments and the attributes of Bonus they set
      ARGUMENTS = { category: :assignment, from: :period_start, to: :period_end, amount: :amount, note: :note }.freeze
      private_constant :ARGUMENTS

      EXISTS_HINT =
        'A bonus for the same consumer and period exists, so nothing was added. ' \
        'If its amount is wrong, call again with its `id`, which works only for ' \
        'origin mcp. Otherwise the admin changes it in the settings, and also ' \
        'adds a second bonus for the same period there.'.freeze
      private_constant :EXISTS_HINT

      def self.perform(**args)
        require_without_id(args[:id], args, NEEDED)
        stored = own_entry(Bonus.all, args[:id]) if args[:id]
        assignment = assignment_of(args[:category], car_of(args), stored)
        args = with_date(with_date(args, :from), :to)
        attributes = { **attributes_from(args, ARGUMENTS), assignment: }

        record_payment(
          Bonus.all,
          reference: nil,
          id: args[:id],
          attributes:,
          match: Bonus.new(attributes.slice(:assignment, :period_start, :period_end)).slice(:category, :car_id, :period_start, :period_end),
          arguments: ARGUMENTS,
          exists_hint: EXISTS_HINT,
        ) { serialize(it) }
      end

      # The consumer as Bonus#assignment holds it. A call with `id` keeps the
      # one of the `stored` entry, also its car, unless it names another one.
      def self.assignment_of(category, car, stored)
        category ||= stored.category
        if car
          raise ArgumentError, "`car` belongs to the category car, not to #{category}." unless category == 'car'

          return "car_#{car.id}"
        end

        category == stored&.category ? stored.assignment : only_assignment(category)
      end
      private_class_method :assignment_of

      # The assignment of a category without a number: the only car needs none
      def self.only_assignment(category)
        possible = Bonus.assignments_by_category
        assignments = possible.fetch(category) { raise ArgumentError, "This instance has no #{category} for a bonus. Possible: #{possible.keys.join(', ')}." }
        raise ArgumentError, "Missing car: this instance has #{car_list}. Ask which one got the bonus." if assignments.many?

        assignments.sole
      end
      private_class_method :only_assignment

      def self.serialize(bonus)
        {
          id: bonus.id,
          category: bonus.category,
          **({ car: bonus.car_id } if bonus.car_id),
          from: bonus.period_start.iso8601,
          to: bonus.period_end.iso8601,
          amount: Precision.round(bonus.amount, :money),
          note: bonus.note,
          origin: bonus.origin,
        }
      end
      private_class_method :serialize
    end
  end
end
