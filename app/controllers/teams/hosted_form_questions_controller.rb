module Teams
  # The questions in a form. Nothing changes for people until the form is published again.
  class HostedFormQuestionsController < HostedFormsBaseController
    include ModelChanges

    before_action :load_hosted_form
    before_action :authorize_manage
    before_action :load_question, only: %i[edit update destroy move]

    def new
      @question = @hosted_form.questions.build(kind: 'text')
    end

    def edit; end

    def create
      @question = HostedFormQuestion.new(hosted_form: @hosted_form, **question_params)
      save_and_redirect(:new)
    end

    def update
      @question.assign_attributes(question_params)
      save_and_redirect(:edit)
    end

    def destroy
      @question.destroy!
      log.hosted_form_changed(changes: { 'id' => @question.id, 'removed' => @question.name })
      redirect_to_form(t('.success'))
    end

    def move
      @hosted_form.move_question(@question, up: params[:direction] == 'up')
      redirect_to_form
    end

    private

    def load_question
      @question = @hosted_form.questions.find_by(id: params[:id])
      render_not_found unless @question
    end

    def save_and_redirect(page)
      changes = changes_to_log(@question)
      if @question.save
        log.hosted_form_changed(changes: changes.merge('id' => @question.id))
        redirect_to_form(t('.success'))
      else
        render page, status: :unprocessable_content
      end
    end

    def redirect_to_form(success = nil)
      flash[:success] = success if success
      redirect_to team_hosted_form_path(@team, @hosted_form.uuid, anchor: 'questions')
    end

    def question_params
      params.require(:hosted_form_question).permit(:kind, :ask, :help, :optional, :options_text)
        .to_h.symbolize_keys
    end
  end
end
