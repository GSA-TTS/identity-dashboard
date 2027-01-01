# frozen_string_literal: true

module NDS
  # NDS pill stepper (`.progress`) for multi-step flows. Completed steps show a check, the
  # current step is marked `aria-current="step"`, and status is announced to screen readers.
  class ProgressComponent < ViewComponent::Base
    attr_reader :steps, :current_step, :label, :tag_options

    # @param steps [Array<String>] translated step labels
    # @param current_step [Integer] zero-based index of the current step
    def initialize(steps:, current_step:, label: 'Progress', **tag_options)
      @steps = steps
      @current_step = current_step.to_i
      @label = label
      @tag_options = tag_options
    end

    def css_class
      ['progress', *tag_options[:class]]
    end

    def step_options(index)
      {
        class: 'progress__step',
        data: { complete: (true if completed?(index)) }.compact,
        aria: { current: ('step' if current?(index)) }.compact,
      }
    end

    def current?(index)
      index == current_step
    end

    def completed?(index)
      index < current_step
    end

    def status_text(index)
      return t('nds.progress.complete') if completed?(index)

      t('nds.progress.not_complete') unless current?(index)
    end
  end
end
