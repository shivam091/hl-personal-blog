# encoding: UTF-8

class PushSubscriptionsController < ApplicationController
  def index
    @push_subscriptions = PushSubscription.order(created_at: :desc, _id: :desc).to_a
  end

  # Subscribing the same browser again only refreshes its keys, since the
  # endpoint is what names it.
  def create
    subscription = PushSubscription.find_or_initialize_by(endpoint: subscription_params[:endpoint].to_s)
    subscription.assign_attributes(p256dh: subscription_params.dig(:keys, :p256dh).to_s,
      auth: subscription_params.dig(:keys, :auth).to_s, user_agent: request.user_agent)

    if subscription.save
      flash[:notice] = "Turned on notifications for #{subscription.device}."
      head :created
    else
      render json: {errors: subscription.errors.full_messages}, status: :unprocessable_content
    end
  end

  def destroy
    subscription = PushSubscription.find(params[:id])
    subscription.destroy
    redirect_to push_subscriptions_path, notice: "Turned off notifications for #{subscription.device}.", status: :see_other
  end

  # By endpoint, since a browser turning itself off knows its endpoint but
  # not the id it was stored under.
  def unsubscribe
    PushSubscription.where(endpoint: params[:endpoint].to_s).destroy_all
    flash[:notice] = "Turned off notifications for this device."
    head :no_content
  end

  def send_test
    sent = PushSubscription.notify(title: "Test notification", body: "Sync failures will show up like this.",
      path: push_subscriptions_path, tag: "test")
    redirect_to push_subscriptions_path, status: :see_other,
      **(sent.positive? ? {notice: "Sent a test to #{helpers.pluralize(sent, "device")}."} : {alert: "No device could be reached."})
  end

  private

  # Sliced first, so the expirationTime and wrapped copy the browser's JSON
  # also carries aren't logged as unpermitted on every subscribe.
  def subscription_params
    params.slice(:endpoint, :keys).permit(:endpoint, keys: %i[p256dh auth])
  end
end
