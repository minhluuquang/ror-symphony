module Api
  module V1
    class RefreshController < BaseController
      def create
        command = OrchestratorCommand.create!(
          command_type: "refresh",
          status: "pending",
          payload: refresh_payload,
          requested_at: Time.current
        )

        render json: {
          command: command.as_json(only: %i[id command_type status payload requested_at])
        }, status: :accepted
      end

      private

      def refresh_payload
        refresh = params[:refresh]
        refresh.respond_to?(:permit!) ? refresh.permit!.to_h : {}
      end
    end
  end
end
