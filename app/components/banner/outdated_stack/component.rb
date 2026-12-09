# The hint that the images of this installation lag behind: the databases
# behind the ones HELIOS installs, or HELIOS behind its own releases. For the
# admin, with a "remind me later" (see
# ApplicationHelper#outdated_stack?). The text names what the update server
# found, the button offers HELIOS as the way out.
#
# With HELIOS the admin has missed its own hint, so the button opens HELIOS. It
# names no page there: Watchtower installs a patch only within its configured
# limits, and other updates need a button among the services.
#
# The update server sends one entry per component, each with one reason:
#
# - `end_of_life`: the release line gets no more patches
# - `patch_available`: the release line has a newer patch than the installed
#   one
# - `upgrade_available`: the release line still gets patches, but HELIOS
#   installs a newer one
#
# HELIOS itself comes with `patch_available` only: a newer release is out for
# a while.
#
# The text calls each of them outdated, in one short sentence.
#
# A later server can name a component or a reason that is not here. Such an
# entry is left out, and a hint without a known entry is not rendered.
class Banner::OutdatedStack::Component < ViewComponent::Base
  # The name of each component and the parts of its version that form a
  # release line: PostgreSQL counts the major version, like 17, Redis and
  # InfluxDB the minor version too, like 7.4 and 2.7.
  COMPONENTS = {
    'postgresql' => { name: 'PostgreSQL', line_segments: 1 },
    'redis' => { name: 'Redis', line_segments: 2 },
    'influxdb' => { name: 'InfluxDB', line_segments: 2 },
  }.freeze
  private_constant :COMPONENTS

  REASONS = %w[end_of_life patch_available upgrade_available].freeze
  private_constant :REASONS

  def initialize(entries:, helios:)
    super()

    known = entries.select { known?(it) }
    # Only a HELIOS that runs here can be outdated, or the button would offer
    # HELIOS beside the text that calls it outdated
    @helios_entry = known.find { it[:component] == 'helios' && it[:reason] == 'patch_available' } if helios
    @entries = known.select { COMPONENTS.key?(it[:component]) }
    @helios = helios
  end

  attr_reader :entries, :helios_entry, :helios

  def render? = entries.any? || helios_entry.present?

  # The x is a form of its own, which is a block as high as a line of text and
  # would hold the x at its top. A flex form centers it like a link.
  def call
    render Banner::Component.new(
      button: { href: helios_url(campaign: 'outdated-stack'), label: button_label, icon: 'sun', target: '_blank', rel: 'noopener' },
      dismiss: { type: :button, href: snooze_outdated_stack_path, title: t('.snooze'), form: { class: 'flex' } },
    ).with_content(text)
  end

  private

  # e.g. "InfluxDB 2.7, PostgreSQL 17, Redis 8.10 and HELIOS 1.7.0 are
  # outdated.", each name in bold. Short, so it fits one line on a desktop.
  def text
    components = entries.map { component(COMPONENTS.dig(it[:component], :name), release_line(it)) }
    # HELIOS reports its version with a "v", like v1.7.0
    components << component('HELIOS', helios_entry[:version].to_s.delete_prefix('v')) if helios_entry

    t('.outdated_html', components: to_sentence(components), count: components.size)
  end

  def component(name, version)
    safe_join([tag.strong(name), version], ' ')
  end

  # On a phone the button says only HELIOS, so the text keeps the width
  def button_label
    safe_join([tag.span(full_button_label, class: 'max-sm:hidden'), tag.span('HELIOS', class: 'sm:hidden')])
  end

  # An outdated HELIOS alone has nothing to update in HELIOS, only Watchtower
  # to check there, so the button only opens it
  def full_button_label
    if !helios
      t('.button')
    elsif entries.empty?
      t('.button_open')
    else
      t('.button_helios')
    end
  end

  def known?(entry)
    (COMPONENTS.key?(entry[:component]) || entry[:component] == 'helios') &&
      entry[:reason].in?(REASONS) && entry[:version].present?
  end

  def release_line(entry)
    entry[:version].to_s.split('.').first(COMPONENTS.dig(entry[:component], :line_segments)).join('.')
  end
end
