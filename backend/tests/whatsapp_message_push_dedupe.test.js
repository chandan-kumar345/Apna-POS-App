const mongoose = require('mongoose');
const PushService = require('../src/services/pushNotificationService').constructor;

const mockUsers = [];
jest.mock('../src/models/User', () => ({
  findById: jest.fn((id) => ({
    select: () => ({
      lean: async () => mockUsers.find((u) => String(u._id) === String(id)) || null,
    }),
  })),
  findByIdAndUpdate: jest.fn((id, update) => ({
    select: () => ({
      lean: async () => {
        const user = mockUsers.find((u) => String(u._id) === String(id));
        if (user && update?.$set) {
          Object.assign(user, update.$set);
        }
        return user || null;
      },
    }),
  })),
  updateMany: jest.fn(async (filter, update) => {
    for (const user of mockUsers) {
      const notSameUser = !filter?._id?.$ne || String(user._id) !== String(filter._id.$ne);
      const tokenMatches = !filter?.pushToken || user.pushToken === filter.pushToken;
      if (notSameUser && tokenMatches && update?.$unset?.pushToken) {
        delete user.pushToken;
        delete user.pushPlatform;
      }
    }
    return { modifiedCount: 1 };
  }),
  find: jest.fn(() => ({
    select: () => ({
      lean: async () => mockUsers.filter((u) => Boolean(u.pushToken)),
    }),
  })),
}));

jest.mock('../src/models/Business', () => ({
  findById: jest.fn(() => ({
    select: () => ({
      lean: async () => ({ ownerId: mockUsers[0]?._id }),
    }),
  })),
  findOne: jest.fn(() => ({
    select: () => ({
      lean: async () => null,
    }),
  })),
}));

describe('WhatsApp message push notification deduplication & transport contract', () => {
  let service;
  const originalFetch = global.fetch;

  beforeEach(() => {
    mockUsers.length = 0;
    service = new PushService();
    jest.spyOn(service, '_getServiceAccount').mockReturnValue({ project_id: 'test-project' });
    jest.spyOn(service, '_getGoogleAccessToken').mockResolvedValue('test-oauth-token');
    global.fetch = jest.fn(async () => ({
      ok: true,
      status: 200,
      json: async () => ({ name: 'projects/test-project/messages/1' }),
    }));
    jest.spyOn(console, 'log').mockImplementation(() => {});
  });

  afterEach(() => {
    jest.restoreAllMocks();
    global.fetch = originalFetch;
  });

  test('Android whatsapp_message push uses data-only payload with canonical IDs so OS does not post a second banner', async () => {
    await service.sendPushNotification({
      token: 'android-device-token-1',
      platform: 'android',
      title: 'WhatsApp: Rahul',
      message: 'Is my order ready?',
      data: {
        type: 'whatsapp_message',
        notificationId: 'notif_101',
        messageId: 'msg_202',
        wamid: 'wamid.HBg303',
        chatId: 'chat_404',
        entityId: 'chat_404',
      },
    });

    expect(global.fetch).toHaveBeenCalledTimes(1);
    const payload = JSON.parse(global.fetch.mock.calls[0][1].body).message;
    expect(payload.notification).toBeUndefined();
    expect(payload.android.notification).toBeUndefined();
    expect(payload.android.priority).toBe('HIGH');
    expect(payload.data.type).toBe('whatsapp_message');
    expect(payload.data.notificationId).toBe('notif_101');
    expect(payload.data.messageId).toBe('msg_202');
    expect(payload.data.wamid).toBe('wamid.HBg303');
    expect(payload.data.chatId).toBe('chat_404');
  });

  test('sendPushNotification suppresses duplicate wamid/messageId dispatches to the same token beyond 10s', async () => {
    const nowSpy = jest.spyOn(Date, 'now').mockReturnValue(1_000_000);

    await service.sendPushNotification({
      token: 'android-device-token-2',
      platform: 'android',
      title: 'WhatsApp: Rahul',
      message: 'Hi',
      data: { type: 'whatsapp_message', wamid: 'wamid.repeat.1', messageId: 'msg_1' },
    });

    // Advance 30 seconds (past 10s content debounce, inside 5m messageId window)
    nowSpy.mockReturnValue(1_030_000);
    await service.sendPushNotification({
      token: 'android-device-token-2',
      platform: 'android',
      title: 'WhatsApp: Rahul',
      message: 'Hi',
      data: { type: 'whatsapp_message', wamid: 'wamid.repeat.1', messageId: 'msg_1' },
    });

    // Different message with same text "Hi" IS allowed after 10s content debounce
    await service.sendPushNotification({
      token: 'android-device-token-2',
      platform: 'android',
      title: 'WhatsApp: Rahul',
      message: 'Hi',
      data: { type: 'whatsapp_message', wamid: 'wamid.distinct.2', messageId: 'msg_2' },
    });

    expect(global.fetch).toHaveBeenCalledTimes(2);
  });

  test('registerDeviceToken evicts duplicate physical tokens across users and sendPushNotificationToBusiness pushes once per device', async () => {
    const bizId = new mongoose.Types.ObjectId();
    const user1Id = new mongoose.Types.ObjectId();
    const user2Id = new mongoose.Types.ObjectId();
    mockUsers.push(
      { _id: user1Id, businessId: bizId, pushToken: 'shared-phone-token', pushPlatform: 'android' },
      { _id: user2Id, businessId: bizId, pushToken: 'shared-phone-token', pushPlatform: 'android' }
    );

    await service.registerDeviceToken(user1Id, 'shared-phone-token', 'android', bizId);
    await service.registerDeviceToken(user2Id, 'shared-phone-token', 'android', bizId);

    const cached = service.businessTokensCache.get(bizId.toString());
    expect(cached.devices).toHaveLength(1);
    expect(cached.devices[0].userId).toBe(user2Id.toString());

    await service.sendPushNotificationToBusiness({
      businessId: bizId,
      title: 'WhatsApp: Priya',
      message: 'Hello!',
      data: {
        type: 'whatsapp_message',
        wamid: 'wamid.single.device',
        chatId: 'chat_priya',
      },
    });

    expect(global.fetch).toHaveBeenCalledTimes(1);
  });
});
