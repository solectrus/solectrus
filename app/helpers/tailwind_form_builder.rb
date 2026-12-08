class TailwindFormBuilder < ActionView::Helpers::FormBuilder # rubocop:disable Metrics/ClassLength
  attr_reader :template, :options, :object_name

  # The ui-form classes make a group a card of cells on a phone, see
  # ui_form.css. A stacked group puts each label above its input there. The
  # footer explains the group below the card. A flush group has no space of
  # its own on a wide screen, for a layout that spaces its groups itself. A
  # compact group has less, for a long form like the one of a price.
  def group(title: nil, stacked: false, footer: nil, flush: false, compact: false, &)
    top, bottom = (compact ? %w[pt-2 mb-6] : %w[pt-4 mb-10]) unless flush
    safe_join(
      [
        (tag.div(title, class: 'ui-form-header text-muted text-callout md:text-body') if title),
        tag.div(class: ['ui-form-group grid grid-cols-1 gap-4', top, (bottom unless footer), ('ui-form-stacked' if stacked)], &),
        (tag.p(multiline(footer), class: 'ui-form-footer mt-3 mb-10 text-caption text-muted') if footer),
      ].compact,
    )
  end

  def actions(&)
    tag.div(class: 'mt-10 flex justify-between', &)
  end

  def submit(title)
    render Ui::Button::Component.new(type: :submit, label: title)
  end

  def text_field(method, **, &)
    input_field(:text_field, method, **, &)
  end

  # The label is also the placeholder: a phone shows it in place of the label
  # (see ui_form.css). A text area without a label shows its name.
  def text_area(method, **options, &)
    input_field(:text_area, method, placeholder: options[:label] || label_text(method, options.except(:label)), **options, &)
  end

  # An amount of money has the currency as its unit and at least two decimals.
  # A field without negative values gets the keypad of digits and the decimal
  # separator on a phone. That keypad has no minus, so a field that takes a
  # negative value keeps the full keyboard.
  def number_field(method, currency: false, **options, &)
    options = { suffix: Currency.symbol, value: Currency.input_value(object.public_send(method)) }.merge(options) if currency
    options = { inputmode: 'decimal' }.merge(options) if (options[:in]&.begin || options[:min])&.then { it.to_f >= 0 }
    input_field(:number_field, method, **options, &)
  end

  def password_field(method, **options)
    hint = options.delete(:hint)
    input_field(:password_field, method, hint: hint, **options) do
      tag.span(hint, class: 'mt-3 label-hint') if hint
    end
  end

  %i[date_field datetime_local_field].each do |field_type|
    define_method(field_type) { |method, **options, &block| input_field(field_type, method, **options, &block) }
  end

  # label_class adds to the class of the label, for example to hide it on a
  # phone, where the header of the group names the field
  def select(method, choices = nil, options = {}, html_options = {}, &)
    page_autofocus!(html_options)
    hint = options.delete(:hint)
    label = label_text(method, options)
    label_class = options.delete(:label_class)
    options.delete(:label)
    html_options[:class] = [
      html_options[:class],
      'form-select w-full',
      ('input-error' if error?(method)),
    ].compact.join(' ')

    tag.div class: 'form-control' do
      label(method, class: ['label', label_class].compact.join(' ')) do
        tag.span(label, class: 'label-text')
      end +
        safe_join(
          [
            super,
            (hint_tag(hint) if hint),
            errors(method),
          ].compact,
        )
    end
  end

  def check_box(method, **options)
    hint = options.delete(:hint)
    # Pull the label out before calling super, so it never leaks onto the input
    # as an HTML attribute. May be an html_safe string (e.g. label text plus an
    # info tooltip).
    label_content = label_text(method, options)
    options.delete(:label)
    options[:class] = [
      options[:class],
      'form-checkbox',
      ('mt-0.5' if hint),
    ].compact.join(' ')

    tag.div class: [
              'form-control mt-1 flex-row gap-3',
              hint ? 'items-start' : 'items-center',
            ] do
      super(method, options) +
        label(method, class: 'label flex flex-col py-0') do
          safe_join(
            [
              tag.span(label_content, class: 'label-text'),
              (tag.span(hint, class: 'label-hint') if hint),
            ].compact,
          )
        end + errors(method)
    end
  end

  private

  delegate :tag, :link_to, :safe_join, :render, to: :template

  # The form of a list entry (see FormPageHelper#form_page_with) focuses a
  # field in the modal of the desktop only. On its page or in the sheet of a
  # phone, iOS would open the keyboard or a picker right at the slide.
  def page_autofocus!(html_options) = options[:form_page] && (html_options[:autofocus] &&= @template.form_in_modal?)

  # `errors: false` keeps the errors of the field for a place of the caller's
  # own. The field still shows that it has one.
  def input_field(field_type, method, **options, &)
    page_autofocus!(options)
    hint = options.delete(:hint)
    show_errors = options.delete(:errors) != false
    suffix = options.delete(:suffix)
    show_label = options[:label] != false
    options.delete(:label) unless show_label
    options[:class] = input_classes(options, method)
    options[:style] = suffix_padding(suffix, options[:style]) if suffix

    input =
      @template.public_send(
        field_type,
        @object_name,
        method,
        objectify_options(options),
      )
    input = with_suffix(input, suffix) if suffix

    tag.div class: 'form-control' do
      safe_join([(input_label(method, options) if show_label), input, *below_input(method, hint, show_errors, &)].compact)
    end
  end

  # The content of the block, or else the hint, and the errors. A block of a
  # template writes into its buffer, so capture takes its content from there.
  def below_input(method, hint, show_errors, &block)
    [(block ? @template.capture(&block) : (hint_tag(hint) if hint)), (errors(method) if show_errors)]
  end

  def input_classes(options, method)
    [
      options[:class],
      'form-input',
      ('input-error' if error?(method)),
      (options[:maxlength] ? 'w-20' : 'w-full'),
    ].compact.join(' ')
  end

  # Keep the text and the spin buttons of a number clear of the suffix pinned
  # to the right edge. The space grows with the suffix, about 1ch for each
  # character, so "l/100 km" gets more of it than "kWh".
  def suffix_padding(suffix, style)
    ["padding-right: calc(#{suffix.to_s.length}ch + 1.5rem)", style].compact.join('; ')
  end

  def input_label(method, options)
    label(method, class: 'label') do
      tag.span(label_text(method, options), class: 'label-text')
    end
  end

  # Pin a unit (e.g. "km") to the right edge of the input
  def with_suffix(input, suffix)
    tag.div(class: 'ui-form-input relative') do
      input +
        tag.span(
          suffix,
          class:
            'absolute inset-y-0 right-3 flex items-center text-muted pointer-events-none',
        )
    end
  end

  # Render a hint below an input, honoring embedded newlines as line breaks.
  # A hint of markup, like a line of status before its text, stays as it is.
  def hint_tag(hint) = tag.span(hint.html_safe? ? hint : multiline(hint), class: 'mt-3 label-hint')

  def multiline(text) = safe_join(text.split("\n"), tag.br)

  def label_text(method, options)
    options.fetch(:label) { object.class.human_attribute_name(method) }
  end

  def errors_for(method) = object&.errors&.[](method)

  def error?(method) = errors_for(method).present?

  def errors(method)
    return unless errors_for(method)

    tag.ul class: 'mt-2 text-callout text-signal-negative' do
      safe_join(errors_for(method).map { |error| tag.li(error) })
    end
  end
end

# The Rails default is wrapping the error field into <div class="fields_with_error">...</div>
# This makes styling complicated, so just render the plain html tag.
# Error handling is done by `input_field`.
ActionView::Base.field_error_proc = ->(html_tag, _instance) { html_tag }
