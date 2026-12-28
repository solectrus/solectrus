module McpServer
  module Tools
    # Enters a charge of a car away from the wallbox, as the admin does in the
    # form of a charging session. The time of the charge finds the session
    # (see ChargingSession.for_charge): a session in the same time is the same
    # charge, and a proposal of the build gets the values of the receipt and
    # counts from then on. The tool deletes nothing.
    #
    # The address goes through the same lookup as in the form. A hint tells
    # an address that Nominatim does not find, which the charge keeps as text
    # (see ChargingSession::Location). A position tells where a person was, so
    # the answer gives the address, the found address and the position only
    # while the admin allows locations (see McpServer::Sensors).
    class SetOffsiteSession < Base
      extend Recording

      # The arguments that a call without `id` needs, because they find or add
      # the entry (see Recording#require_without_id)
      NEEDED = %i[car started_at].freeze
      private_constant :NEEDED

      tool_name 'set_offsite_session'
      title 'Enter a charge of a car away from the wallbox'
      description <<~TEXT.strip
        Records a charge of an electric car at a public station or another
        wallbox, for example from the receipt of a charging provider. Not for
        the own wallbox: those charges come from the measurements.

        The car and the time find the charge. A car charges at one station at
        a time, so a charge in the same time is changed. A proposal that
        SOLECTRUS found from the state of charge of the car, with up to an
        hour around it, gets the values and counts from then on: the answer
        is `accepted`. Otherwise a new charge is added.

        If the receipt names no time, never invent one: look in
        get_charging_sessions first. The charge can be there already, or as a
        proposal of that day, which its `id` accepts without a time. If neither
        is there, ask for the time.

        `kwh` and `cost` are required for a new charge: the energy that the
        receipt bills and its total cost in the system currency (see
        get_system_info). When a charge changes, an argument that is left out
        keeps its value, and null clears an optional one.

        If `found_address` names another town than the receipt, tell the user.
      TEXT
      input_schema(
        properties: {
          car: {
            type: 'integer',
            minimum: 1,
            maximum: Sensor::Cars::MAX,
            description: 'The number of the car, as get_system_info lists it.',
          },
          started_at: {
            type: 'string',
            format: 'date-time',
            description: 'Start of the charge, ISO 8601 with offset, e.g. "2026-03-15T14:05:00+01:00".',
          },
          ended_at: {
            type: 'string',
            format: 'date-time',
            description: 'End of the charge, ISO 8601 with offset.',
          },
          kwh: {
            type: 'number',
            exclusiveMinimum: 0,
            description: 'The billed energy in kWh.',
          },
          cost: {
            type: 'number',
            minimum: 0,
            description: 'The total cost of the charge.',
          },
          power_type: {
            type: %w[string null],
            enum: [*ChargingSession.power_types.keys, nil],
            description: '"ac" or "dc".',
          },
          provider: {
            type: %w[string null],
            description: 'The charging provider or the tariff, e.g. the name on the receipt.',
          },
          evse_id: {
            type: %w[string null],
            description: 'The ID of the charge point, e.g. "DE*ABC*E123456".',
          },
          address: {
            type: %w[string null],
            description: 'The address of the station, e.g. "Main Street 15, 12345 Town".',
          },
          note: Recording::NOTE_PROPERTY,
          id: Recording.id_property(*NEEDED, entry: 'a proposal or of an entry with origin mcp'),
        },
      )
      writes idempotent: true, destructive: true

      # What the tool records, for the instructions of the server
      def self.records = 'a charge of a car away from the wallbox'

      def self.available? = write_enabled? && Car.configured.any?

      # The arguments and the attributes of ChargingSession they set
      ARGUMENTS = {
        started_at: :started_at,
        ended_at: :ended_at,
        kwh: :kwh,
        cost: :cost,
        power_type: :power_type,
        provider: :provider,
        evse_id: :evse_id,
        address: :address,
        note: :note,
      }.freeze
      private_constant :ARGUMENTS

      EXISTS_HINT =
        'A charge of the car on the same day with the same energy and cost ' \
        'exists, so nothing was added. To correct it, call again with its `id`, ' \
        'which works only for origin mcp. If this is another charge, the admin ' \
        'adds it in the browser.'.freeze
      private_constant :EXISTS_HINT

      NOT_FOUND_HINT =
        'The charge is saved with the address as text, but no street or building ' \
        'was found for it, so the address gives no position. Tell the user, and ' \
        'do not try other spellings.'.freeze
      private_constant :NOT_FOUND_HINT

      def self.perform(id: nil, **args)
        require_without_id(id, args, NEEDED)
        car = car_of(args)
        times = times_of(args)

        session = id ? session_of(id, car:, **times) : ChargingSession.for_charge(car:, **times)
        previous = ChargingSessions.serialize(session) if session.persisted?
        uncertain = uncertain?(session, id:, **times)

        # The car too only after `previous`, so the answer shows the move
        session.assign_attributes({ car: }.compact.merge(attributes_from(args.merge(times), ARGUMENTS)))
        twin = ChargingSession.twin_of(session) if uncertain
        return { result: 'exists', entry: ChargingSessions.serialize(twin), hint: EXISTS_HINT } if twin

        result = save_session(session)
        {
          result:,
          entry: ChargingSessions.serialize(session),
          previous: (previous if result.in?(%w[updated accepted])),
          hint: (NOT_FOUND_HINT if session.address_not_found?),
        }.compact
      end

      # Whether the charge of the call can be one that was entered before (see
      # ChargingSession.twin_of): a new session, or a proposal that only the
      # margin around it finds, because it can be the stop beside this charge.
      # An `id` names the charge.
      def self.uncertain?(session, id:, started_at: nil, ended_at: started_at)
        return false if id

        session.new_record? || (session.proposal? && !session.overlap?(started_at, ended_at))
      end
      private_class_method :uncertain?

      # Saves the session with the address lookup of the form, and returns what
      # happened to it. A save accepts a proposal.
      def self.save_session(session)
        proposal = session.proposal?
        result = save_entry(session, ARGUMENTS) { ChargingSession::AddressLookup.new(session).save }

        proposal && result == 'updated' ? 'accepted' : result
      end
      private_class_method :save_session

      # The session of an id: an open proposal, which the call accepts, or a
      # charge that an AI agent entered. The build found the car and the time
      # of a proposal, so a call with others means another charge.
      def self.session_of(id, **charge)
        proposal = ChargingSession.proposals.find_by(id:)
        return own_entry(ChargingSession.offsite, id) unless proposal
        return proposal if proposal.fits_charge?(**charge)

        raise ArgumentError,
              "Nothing was saved: proposal #{id} is a charge of car #{proposal.car_id} at #{proposal.started_at.iso8601}, " \
              'which does not fit the car or the time of the call. Without id, the car and the time find the charge.'
      end
      private_class_method :session_of

      # The times that the call gives
      def self.times_of(args)
        %i[started_at ended_at].filter_map { [it, iso_time(args[it], it.to_s)] if args[it] }.to_h
      end
      private_class_method :times_of
    end
  end
end
