# A card of its own in the middle of the page, for a page outside the app,
# like the login, the lockup or the access for an AI agent. It stands on the
# chrome of the blank layout. `icon:` puts an icon in a circle beside the
# title, in the `tone` of the page, as Ui::Notice has them: `:info`, `:attention` or `:danger`.
# `subtitle:` is a line below the title. The content follows.
#
#   = render Ui::Card::Component.new(title: t('login.title'), icon: 'lock') do
#     = render 'form'
class Ui::Card::Component < ViewComponent::Base
  def initialize(title:, subtitle: nil, icon: nil, tone: :info)
    super()
    @title = title
    @subtitle = subtitle
    @icon = icon
    @tone = Ui::Notice::Component.tone_classes(tone)
    @icon_class = Ui::Notice::Component.tone_icon_class(tone)
  end

  def call
    tag.div(class: 'mx-auto w-full max-w-md px-4 py-10') do
      tag.div(class: 'relative rounded-card bg-raised p-6 text-fg shadow-xl ring-1 ring-raised-ring sm:p-8') do
        safe_join([header, (tag.p(@subtitle, class: 'mt-3 text-subhead text-muted') if @subtitle), content].compact)
      end
    end
  end

  private

  def header
    title = render(Ui::Heading::Component.new.with_content(@title))
    return title unless @icon

    tag.div(class: 'flex items-center gap-4') do
      safe_join([tag.div(icon(@icon, class: ['text-xl', @icon_class]), class: ['flex size-12 shrink-0 items-center justify-center rounded-full', @tone]), title])
    end
  end
end
