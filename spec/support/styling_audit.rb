# Counts the classes that bypass the design system, for each feature folder:
# colors of the Tailwind palette instead of a token, variants for dark mode,
# text sizes of their own (`text-[0.65rem]`), loose corners, loose focus rings and
# the look of a part built by hand outside the Ui:: kit.
# spec/design_system/styling_spec.rb
# compares the counts with a baseline. A count goes up only for a reason.
module StylingAudit
  PALETTE = 'slate|gray|zinc|neutral|stone|red|orange|amber|yellow|lime|green|emerald|teal|cyan|' \
            'sky|blue|indigo|violet|purple|fuchsia|pink|rose|mauve|olive|mist|taupe'.freeze
  private_constant :PALETTE

  METRICS = {
    # A color of the palette, like `bg-gray-100` or `text-white`, with any
    # variant before it. A token names the role instead, like `bg-surface`.
    'raw_color' => /
      (?<![\w-])
      (?:bg|text|border(?:-[trblxy])?|ring|ring-offset|divide|outline|from|via|to|
         fill|stroke|placeholder|decoration|accent|caret|shadow)
      -(?:(?:#{PALETTE})-\d{2,3}|white|black)
      (?![\w-])
    /x,
    # A color written as a value instead of a token: an arbitrary value in a
    # class, like `bg-[rgb(148_163_184/0.15)]`, a hex color, or a color of the
    # palette read in CSS, like `var(--color-slate-800)`. The definitions of
    # the tokens count too, so a new one stands out in the review.
    'raw_value' => /
      (?:(?<![\w-])[a-z-]+-\[(?:\#\h{3,8}\]|rgba?\(|hsla?\(|oklch\(|oklab\(|color-mix\())
      |(?<![\w&-])\#\h{3}(?:\h{3}(?:\h{2})?)?(?!\h|[\w-])
      |var\(--color-(?:#{PALETTE})-\d{2,3}\)
    /x,
    # A variant for dark mode. A token has its dark value in its definition.
    # A `.dark` block in CSS counts as well.
    'dark_variant' => /(?<![\w-])dark:(?=[\w\[])|(?<![\w)\]])\.dark(?=\s*[{,]|\s+[.\w#:\[])/,
    # A text size outside the type scale, like `text-[0.65rem]`. A size in
    # `em` is a ratio to the text around it, like the unit beside a value, and
    # a `clamp()` grows with its container, so neither counts.
    'arbitrary_text' => /(?<![\w-])text-\[(?![\d.]+em\]|clamp\()/,
    # A text size of Tailwind, like `text-sm` or `text-2xl`. Its size has no
    # role. The scale has a role for each size the app needs, like
    # `text-callout` for 14px.
    'off_scale_text' => /(?<![\w-])text-(?:xs|sm|base|lg|[2-9]?xl)(?![\w-])/,
    # A corner of a size that has a role, like `rounded-lg` or `rounded-t-xl`.
    # The roles are `rounded-control` (8px), `rounded-tile` (12px) and
    # `rounded-card` (16px). The small corners of a mark or of the outline of a
    # link (`rounded`, `rounded-sm`) and `rounded-full` stay as they are.
    'loose_radius' => /
      (?<![\w-])
      rounded(?:-(?:[trblse]|tl|tr|bl|br|ss|se|es|ee))?
      -(?:md|lg|xl|2xl|3xl|4xl|\[[^\]]*\])
      (?![\w-])
    /x,
    # A focus ring of its own, like `focus:ring-2`, or none, like
    # `focus:outline-none`. The utilities `focus-ring`, `focus-ring-inset` and
    # `focus-ring-chrome` draw the ring of the design system, and
    # `focus-ring-elsewhere` leaves it to another element. Counted only
    # outside the global stylesheets, which define these utilities.
    'loose_focus' => /(?<![\w-])focus(?:-visible|-within)?:(?:ring|outline)(?!\w)/,
    # The look of a part built by hand outside the Ui:: kit: a corner of a
    # role, a ground or a shadow. A text size is typography, not a part, so it
    # does not count. A Ui:: component
    # brings them instead. The press (`click-animation`) and the focus
    # (`focus-ring`) are behavior of the design system, so they do not count.
    # Counted only outside the kit, the helpers and the global stylesheets
    # (see EXEMPT).
    'own_look' => /
      (?<![\w-])
      (?:rounded(?:-[trblse]{1,2})?-(?:segment|control|tile|card)
        |bg-(?:fill|fill-strong|tile|segment-frame|surface|raised|page|canvas)|ui-tile|ui-segment-frame|ui-card
        |shadow(?:-(?:sm|md|lg|xl|2xl|card|glass))?)
      (?![\w-])
    /x,
  }.freeze
  public_constant :METRICS

  # The metrics a folder leaves out. A look is the job of the kit, of the
  # helpers like the form builder and of the global stylesheets. The global
  # stylesheets also define the focus ring.
  EXEMPT = {
    'components/ui' => %w[own_look],
    'helpers' => %w[own_look],
    'stylesheets' => %w[own_look loose_focus],
  }.freeze
  private_constant :EXEMPT

  BASELINE = Rails.root.join('spec', 'design_system', 'baseline.yml')
  private_constant :BASELINE

  FILES = %w[
    app/views/**/*.slim
    app/components/**/*.{slim,rb,css,ts}
    app/helpers/**/*.rb
    app/lib/**/*.rb
    app/frontend/**/*.ts
    app/frontend/stylesheets/*.css
    app/frontend/entrypoints/application.css
  ].freeze
  private_constant :FILES

  # The counts of the code as it is, { folder => { metric => count } }, only
  # with counts above zero. Read once per run.
  def self.counts
    @counts ||= count_files # rubocop:disable ThreadSafety/ClassInstanceVariable -- a spec run is one thread
  end

  def self.count_files
    by_folder = FILES.flat_map { Rails.root.glob(it) }.group_by { folder(it) }.sort.to_h
    counts = by_folder.transform_values do |files|
      text = files.map(&:read).join("\n")
      metrics_for(folder(files.first)).transform_values { text.scan(it).size }.reject { |_, count| count.zero? }
    end
    counts.reject { |_, metrics| metrics.empty? }
  end

  def self.metrics_for(folder) = METRICS.except(*EXEMPT.fetch(folder, []))

  def self.baseline
    @baseline ||= BASELINE.exist? ? YAML.load_file(BASELINE) : {} # rubocop:disable ThreadSafety/ClassInstanceVariable
  end

  def self.write_baseline(counts)
    BASELINE.write(
      "# Written by `UPDATE_BASELINE=1 bin/rspec spec/design_system`, see\n" \
      "# spec/support/styling_audit.rb. A count goes up only for a reason.\n" \
      "#{counts.to_yaml.delete_prefix("---\n")}",
    )
  end

  # The feature folder below app/views or app/components, the helpers, the
  # classes of app/lib like the colors of the sensors, the scripts of the
  # frontend, or the global stylesheets
  def self.folder(file)
    case file.relative_path_from(Rails.root).to_s
    when %r{\Aapp/(views|components)/([^/]+)/} then "#{Regexp.last_match(1)}/#{Regexp.last_match(2)}"
    when %r{\Aapp/(views|components)/} then Regexp.last_match(1)
    when %r{\Aapp/helpers/} then 'helpers'
    when %r{\Aapp/lib/} then 'lib'
    when %r{\Aapp/frontend/.+\.ts\z} then 'frontend'
    else 'stylesheets'
    end
  end
end
