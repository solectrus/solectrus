# Not part of the Docker image: .dockerignore excludes this file.
#
# Simulates a HELIOS beside the application, so its menu item and the amber
# dot for a pending action can be seen in development.
#
# Development only. In test and production this file does nothing.
#
#   SIMULATE_HELIOS   running | action_required
#                     running         = HELIOS answers, nothing to do
#                     action_required = HELIOS answers and asks for the user
#                     Without it no HELIOS runs, as before.
#
# The simulated HELIOS reports a version like a release of HELIOS. It is a
# recent one, so the update server finds no newer release. To see the hint on
# an outdated HELIOS, simulate it on the update server.
return unless Rails.env.development?

module HeliosCheckSimulation
  STATES = %w[running action_required].freeze
  VERSION = 'v1.11.0'.freeze
  private_constant :STATES, :VERSION

  def version(cached: true)
    simulated ? VERSION : super
  end

  def action_required?
    simulated == 'action_required' || super
  end

  private

  def simulated
    ENV.fetch('SIMULATE_HELIOS', nil).presence_in(STATES)
  end
end

# HeliosCheck lives in app/ and is reloaded, so this runs on every reload.
Rails.application.config.to_prepare do
  HeliosCheck.prepend(HeliosCheckSimulation) unless HeliosCheck < HeliosCheckSimulation
end
