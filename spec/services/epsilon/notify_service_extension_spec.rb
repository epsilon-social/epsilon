# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Epsilon::NotifyServiceExtension do
  subject { NotifyService.new }

  let(:author) { Fabricate(:user).account }
  let(:fan)    { Fabricate(:user).account }

  def status_moderated_as(state)
    status = Fabricate(:status, account: author)
    Fabricate(:epsilon_ai_status_moderation, status: status, state: state)
    status.reload
  end

  it 'drops notifications whose subject status is held for AI moderation' do
    favourite = Fabricate(:favourite, account: fan, status: status_moderated_as(:pending_ai))

    expect { subject.call(author, :favourite, favourite) }
      .to_not change(Notification, :count)
  end

  it 'drops notifications whose subject status was rejected' do
    favourite = Fabricate(:favourite, account: fan, status: status_moderated_as(:rejected))

    expect { subject.call(author, :favourite, favourite) }
      .to_not change(Notification, :count)
  end

  it 'delivers notifications for approved statuses' do
    favourite = Fabricate(:favourite, account: fan, status: status_moderated_as(:approved))

    expect { subject.call(author, :favourite, favourite) }
      .to change(Notification, :count).by(1)
  end
end
