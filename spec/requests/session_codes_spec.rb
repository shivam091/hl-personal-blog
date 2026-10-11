# encoding: UTF-8

require "rails_helper"

RSpec.describe "Session codes", type: :request, signed_out: true do
  def enter_code(code)
    post session_code_path, params: {otp: code}
  end

  def enter_recovery_code(code)
    post session_recovery_code_path, params: {otp: code}
  end

  it "signs in with the authenticator code, returning to the page first asked for" do
    get root_path(q: "css")
    sign_in_password
    follow_redirect!
    expect(response.body).to include(
      "Enter code",
      'autocomplete="one-time-code"',
      'data-controller="code-boxes"'
    )
    expect(response.body.scan('name="otp[]"').size).to eq(AdminSecondFactor::CODE_LENGTH)

    # One box per digit, so the code arrives in pieces.
    enter_code(current_totp_code.chars)

    expect(response).to redirect_to(root_path(q: "css"))
    get root_path
    expect(response).to have_http_status(:ok)
  end

  it "takes the code a step either side of now, for a phone clock that's off" do
    [30.seconds.ago, 30.seconds.from_now].each do |time|
      reset!
      sign_in_password
      enter_code(current_totp_code(at: time))
      expect(response).to redirect_to(root_path), time.to_s
    end
  end

  it "refuses a wrong code or one from minutes ago" do
    sign_in_password

    ["000000", current_totp_code(at: 5.minutes.ago), "", "abc"].each do |code|
      enter_code(code)
      expect(response).to have_http_status(:unprocessable_content), code
      expect(response.body).to include("That code isn&#39;t right, or has already been used.")
    end
    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "refuses a code that has already been used" do
    code = current_totp_code
    sign_in_password
    enter_code(code)
    delete session_path

    sign_in_password
    enter_code(code)

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "takes each recovery code once, however it's typed, and says how many are left" do
    sign_in_password
    get new_session_recovery_code_path
    expect(response.body).to include("Enter recovery code")
    expect(response.body.scan('name="otp[]"').size).to eq(AdminCredentials::RECOVERY_CODE_GROUPS.sum)

    enter_recovery_code("ABCDEFGHJK".chars)

    expect(response).to redirect_to(root_path)
    expect(flash[:notice]).to eq("Signed in with a recovery code. 1 recovery code left.")

    delete session_path
    sign_in_password
    enter_recovery_code("abcde-fghjk")
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "takes only its own kind of code on each page" do
    sign_in_password

    enter_code("mnpqrstuvw")
    expect(response).to have_http_status(:unprocessable_content)
    enter_recovery_code(current_totp_code)
    expect(response).to have_http_status(:unprocessable_content)

    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "can't be reached without passing the password first" do
    [new_session_code_path, new_session_recovery_code_path].each do |path|
      get path
      expect(response).to redirect_to(new_session_path), path
    end

    enter_code(current_totp_code)
    expect(response).to redirect_to(new_session_path)
    enter_recovery_code("mnpqr-stuvw")
    expect(response).to redirect_to(new_session_path)
    get root_path
    expect(response).to redirect_to(new_session_path)
  end

  it "has to be entered within #{Authentication::PASSWORD_PASSED_TTL.inspect} of the password" do
    sign_in_password

    travel(Authentication::PASSWORD_PASSED_TTL + 1.minute) do
      enter_code(current_totp_code)
      expect(response).to redirect_to(new_session_path)
    end
  end

  it "starts over when the credentials change between the steps" do
    sign_in_password
    stub_admin_credentials(password: "a new password")

    enter_code(current_totp_code)

    expect(response).to redirect_to(new_session_path)
  end

  it "stops taking codes, even the right one, after #{AdminSecondFactor::MAX_FAILURES} wrong ones" do
    sign_in_password
    AdminSecondFactor::MAX_FAILURES.times { enter_code("000000") }

    enter_code(current_totp_code)

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Too many wrong codes.")

    travel(AdminSecondFactor::FAILURE_WINDOW + 1.minute) do
      sign_in_password
      enter_code(current_totp_code)
      expect(response).to redirect_to(root_path)
    end
  end
end
