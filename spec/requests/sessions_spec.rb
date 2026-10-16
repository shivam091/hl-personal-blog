# encoding: UTF-8

require "rails_helper"

RSpec.describe "Sessions", type: :request, signed_out: true do
  it "sends signed-out requests to the login page, with no nav" do
    [root_path].each do |path|
      get path
      expect(response).to redirect_to(new_session_path), path
    end

    get new_session_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Sign in", "This application is for authorised users only.")
    expect(response.body).not_to include("Dashboard", "Sign out")
  end

  it "blocks writes too" do
    page = CrawledPage.create!(url: "https://example.com/a", last_modified_at: Time.utc(2026, 7, 5))

    patch request_indexing_crawled_page_path(page)

    expect(response).to redirect_to(new_session_path)
    expect(page.reload.index_requested_at).to be_nil
  end

  it "keeps the health check public" do
    get rails_health_check_path
    expect(response).to have_http_status(:ok)
  end

  it "logs in with the credentials from Rails credentials" do
    sign_in

    expect(response).to redirect_to(root_path)
    follow_redirect!
    expect(response.body).to include("Dashboard", "Sign out")
  end

  it "returns to the page first asked for" do
    get root_path(q: "css")
    sign_in

    expect(response).to redirect_to(root_path(q: "css"))
  end

  it "rejects a wrong username or password" do
    [["admin", "wrong"], ["someone", AuthenticationHelpers::ADMIN_PASSWORD], ["", ""]].each do |username, password|
      sign_in(username: username, password: password)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Incorrect username or password.")
    end

    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "lets nobody in while the credentials aren't set, not even with blank ones" do
    stub_admin_credentials(username: "", password: "")

    sign_in(username: "", password: "")

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Login isn&#39;t set up")
  end

  it "lets nobody in while the TOTP secret isn't set, even with the right password" do
    stub_admin_credentials(totp_secret: "")

    sign_in

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Login isn&#39;t set up")
  end

  it "asks for the code after the password rather than signing in" do
    sign_in_password

    expect(response).to redirect_to(new_session_code_path)
    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "signs out" do
    sign_in
    delete session_path

    expect(response).to redirect_to(new_session_path)
    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "ends sessions when the password changes" do
    sign_in
    stub_admin_credentials(password: "a new password")

    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "ends sessions when the TOTP secret changes" do
    sign_in
    stub_admin_credentials(totp_secret: "KRSXG5CTMVRXEZLUKRSXG5CTMVRXEZLU")

    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "ends sessions after #{Authentication::SESSION_TTL.inspect}" do
    sign_in

    travel(Authentication::SESSION_TTL - 1.minute) { get root_path }
    expect(response).to have_http_status(:ok)

    travel(Authentication::SESSION_TTL + 1.minute) { get root_path }
    expect(response).to redirect_to(new_session_path)
  end

  it "skips the login page when already signed in" do
    sign_in
    get new_session_path

    expect(response).to redirect_to(root_path)
  end

  it "leaves reCAPTCHA off the login form while its keys aren't set" do
    allow(Rails.application.credentials).to receive(:recaptcha) { nil }
    get new_session_path

    expect(response.body).not_to include("recaptcha/api.js", 'data-controller="recaptcha"', "recaptcha_token")
  end
end
