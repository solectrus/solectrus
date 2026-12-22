# == Schema Information
#
# Table name: settings
#
#  id         :bigint           not null, primary key
#  value      :text
#  var        :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
# Indexes
#
#  index_settings_on_var  (var) UNIQUE
#
class Setting < RailsSettings::Base
  cache_prefix { 'v2' }

  field :setup_id, type: :integer
  field :setup_token, type: :string

  field :plant_name, type: :string
  field :operator_name, type: :string

  field :summary_config, type: :json, default: {}

  # Why days of the summaries build again (see Summary::RebuildReason)
  field :summary_rebuilds, type: :json, default: []

  field :sensor_names, type: :hash, default: {}
  field :inverter_as_total, type: :boolean, default: true

  # Whether the amortization page is offered in the navigation at all. Enabled
  # by default so existing installations discover the feature; admins who don't
  # want it can turn it off in the cash flow settings.
  field :enable_amortization, type: :boolean, default: true

  # Whether the amortization calculation is visible to non-admin visitors.
  # Admins always see it; this opt-in exposes it to everyone else.
  field :amortization_public, type: :boolean, default: false

  field :enable_multi_inverter, type: :boolean, default: true
  field :enable_custom_consumer, type: :boolean, default: true
  field :enable_heatpump, type: :boolean, default: true
  field :enable_car, type: :boolean, default: true
  field :enable_forecast, type: :boolean, default: true

  # The heating that burns oil or gas, which the heat pump compares with (see
  # Heatpump::Heating). Until the admin saves it, a gas heating with a
  # condensing boiler is the default. An empty fuel is the choice of no
  # comparison.
  field :heatpump_heating_fuel_type, type: :string, default: 'gas'
  field :heatpump_heating_efficiency, type: :integer, default: 85
  field :heatpump_heating_fixed_costs, type: :float

  # Data access via Model Context Protocol (/mcp). Disabled by
  # default; admins opt in via the system settings. When enabled, access is
  # protected by stateless OAuth (auth code + PKCE), authenticated with the
  # existing admin password - no token is stored. See McpOauth.
  field :mcp_enabled, type: :boolean, default: false

  # Whether MCP also reads the raw InfluxDB data: every measurement of the
  # bucket, not only the configured sensors. Off by default, because the
  # bucket can hold data that SOLECTRUS knows nothing about.
  field :mcp_raw_data, type: :boolean, default: false

  # Whether MCP also reads the locations, like the position of a car. Off by
  # default, because the data goes to the provider of the AI, and a location
  # tells where a person was.
  field :mcp_locations, type: :boolean, default: false

  # Whether MCP also writes: it adds and changes entries like the payments, but
  # deletes nothing. Off by default, because an AI client can act on content
  # that the admin did not check, like an e-mail.
  field :mcp_write, type: :boolean, default: false

  # Rotatable salt mixed into the OAuth signing key. Rotating it invalidates
  # every issued token at once (used to drop all clients when MCP is disabled).
  # Blank until first rotated. See McpOauth.signing_key.
  field :mcp_oauth_secret, type: :string

  def self.seed!
    current_id = Setting.setup_id
    if current_id.nil? || current_id.zero?
      Setting.setup_id = (Price.first&.created_at || Time.current).to_i
    end
    Setting.setup_token ||= SecureRandom.alphanumeric(16)
  end
end
