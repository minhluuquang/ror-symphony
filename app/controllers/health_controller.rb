class HealthController < ActionController::API
  def show
    render plain: "OK"
  end
end
