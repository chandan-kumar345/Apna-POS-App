const request = require('supertest');
const mongoose = require('mongoose');
require('./setup');
const app = require('../src/app');
const User = require('../src/models/User');
const Business = require('../src/models/Business');
const WhatsAppChat = require('../src/models/WhatsAppChat');
const WhatsAppMessage = require('../src/models/WhatsAppMessage');
const tokenService = require('../src/services/tokenService');

describe('WhatsApp Meta Live Chat System (/api/v1/whatsapp/chats & Webhook)', () => {
  let userA, businessA, tokenA;
  let userB, businessB, tokenB;

  beforeEach(async () => {
    // 1. Setup Business A
    userA = await User.create({
      name: 'Owner A',
      email: 'owner_a@apnapos.com',
      passwordHash: 'hashed_password_123',
      role: 'owner',
      status: 'active',
    });

    businessA = await Business.create({
      ownerId: userA._id,
      profile: { name: 'Store A', companyName: 'Store A Retail', phone: '9876543210' },
      address: { city: 'Mumbai', state: 'Maharashtra' },
      // Sending requires an explicitly enabled tenant sender, never global fallback.
      whatsappSettings: { enabled: true, phoneNumberId: '555001', wabaId: '444001', accessToken: 'tenant-test-token' },
    });

    userA.businessId = businessA._id;
    await userA.save();
    tokenA = tokenService.generateAccessToken(userA);

    // 2. Setup Business B
    userB = await User.create({
      name: 'Owner B',
      email: 'owner_b@apnapos.com',
      passwordHash: 'hashed_password_456',
      role: 'owner',
      status: 'active',
    });

    businessB = await Business.create({
      ownerId: userB._id,
      profile: { name: 'Store B', companyName: 'Store B Retail', phone: '9123456789' },
      address: { city: 'Delhi', state: 'Delhi' },
    });

    userB.businessId = businessB._id;
    await userB.save();
    tokenB = tokenService.generateAccessToken(userB);
  });

  afterEach(async () => {
    await WhatsAppChat.deleteMany({});
    await WhatsAppMessage.deleteMany({});
    await Business.deleteMany({});
    await User.deleteMany({});
  });

  it('1. Connects Meta WhatsApp Phone Number ID and persists settings', async () => {
    const res = await request(app)
      .post('/api/v1/whatsapp/chats/connect')
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        phoneNumberId: '1391578214040423',
        phoneNumber: '+919709593705',
        wabaId: 'waba_999888',
        accessToken: 'EAAB_test_token',
      });

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.phoneNumberId).toBe('1391578214040423');

    // Verify GET connection
    const statusRes = await request(app)
      .get('/api/v1/whatsapp/chats/connection')
      .set('Authorization', `Bearer ${tokenA}`);

    expect(statusRes.status).toBe(200);
    expect(statusRes.body.data.connected).toBe(true);
    expect(statusRes.body.data.phoneNumberId).toBe('1391578214040423');
  });

  it('2. Starts a new chat and sends an initial message', async () => {
    const res = await request(app)
      .post('/api/v1/whatsapp/chats/new')
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        customerPhone: '9709593705',
        customerName: 'Rahul Kumar',
        initialMessage: 'Hello Rahul! Welcome to Store A.',
      });

    expect(res.status).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.chat).toBeDefined();
    expect(res.body.data.chat.customerPhone).toBe('919709593705');
    expect(res.body.data.message).toBeDefined();
    expect(res.body.data.message.text).toBe('Hello Rahul! Welcome to Store A.');
    expect(res.body.data.message.direction).toBe('OUTGOING');
  });

  it('3. Sends a reply in an existing conversation and retrieves history', async () => {
    // Create initial chat
    const chat = await WhatsAppChat.create({
      businessId: businessA._id,
      customerPhone: '919876543210',
      customerName: 'Anjali Sharma',
      lastMessage: 'Hi',
      lastMessageAt: new Date(),
      lastMessageDirection: 'INCOMING',
    });

    // Send reply
    const sendRes = await request(app)
      .post(`/api/v1/whatsapp/chats/${chat._id}/messages`)
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        text: 'Thank you for your order! It is being prepared.',
      });

    expect(sendRes.status).toBe(200);
    expect(sendRes.body.data.message.direction).toBe('OUTGOING');
    expect(sendRes.body.data.message.text).toBe('Thank you for your order! It is being prepared.');

    // Fetch messages
    const getRes = await request(app)
      .get(`/api/v1/whatsapp/chats/${chat._id}/messages`)
      .set('Authorization', `Bearer ${tokenA}`);

    expect(getRes.status).toBe(200);
    expect(getRes.body.data.messages.length).toBe(1);
    expect(getRes.body.data.messages[0].text).toBe('Thank you for your order! It is being prepared.');
  });

  it('4. Handles incoming customer message from Meta Webhook and adds to conversation', async () => {
    // Set phone number ID on business A
    businessA.whatsappSettings = {
      enabled: true,
      phoneNumberId: '1391578214040423',
    };
    await businessA.save();

    const webhookPayload = {
      object: 'whatsapp_business_account',
      entry: [
        {
          id: 'waba_123',
          changes: [
            {
              value: {
                messaging_product: 'whatsapp',
                metadata: {
                  display_phone_number: '919876543210',
                  phone_number_id: '1391578214040423',
                },
                contacts: [
                  {
                    profile: { name: 'Customer Priya' },
                    wa_id: '919899112233',
                  },
                ],
                messages: [
                  {
                    from: '919899112233',
                    id: 'wamid.HBg123456789==',
                    timestamp: '1728640000',
                    text: { body: 'Can I add extra cheese to my pizza?' },
                    type: 'text',
                  },
                ],
              },
              field: 'messages',
            },
          ],
        },
      ],
    };

    const hookRes = await request(app)
      .post('/api/v1/whatsapp/webhook')
      .send(webhookPayload);

    expect(hookRes.status).toBe(200);
    expect(hookRes.body.processedMessages).toBe(1);

    // Verify conversation was created
    const chat = await WhatsAppChat.findOne({
      businessId: businessA._id,
      customerPhone: '919899112233',
    });
    expect(chat).toBeDefined();
    expect(chat.customerName).toBe('Customer Priya');
    expect(chat.lastMessage).toBe('Can I add extra cheese to my pizza?');
    expect(chat.unreadCount).toBe(1);

    // Verify message was created
    const msg = await WhatsAppMessage.findOne({
      chatId: chat._id,
      direction: 'INCOMING',
    });
    expect(msg).toBeDefined();
    expect(msg.text).toBe('Can I add extra cheese to my pizza?');
  });

  it('5. Enforces multi-tenant isolation (Business B cannot view Business A chats)', async () => {
    const chatA = await WhatsAppChat.create({
      businessId: businessA._id,
      customerPhone: '919999999999',
      customerName: 'Tenant A VIP',
      lastMessage: 'Secret details',
    });

    const resB = await request(app)
      .get(`/api/v1/whatsapp/chats/${chatA._id}/messages`)
      .set('Authorization', `Bearer ${tokenB}`);

    expect(resB.status).toBe(404);
  });

  it('6. Successfully uploads chat image and sends WhatsApp image message with mediaUrl', async () => {
    // 1. Test image upload to /api/v1/upload/image?folder=whatsapp
    const uploadRes = await request(app)
      .post('/api/v1/upload/image?folder=whatsapp')
      .set('Authorization', `Bearer ${tokenA}`)
      .attach('image', Buffer.from('fake-image-bytes-jpeg'), {
        filename: 'menu_preview.jpg',
        contentType: 'image/jpeg',
      });

    expect(uploadRes.status).toBe(201);
    expect(uploadRes.body.success).toBe(true);
    expect(uploadRes.body.data.imageUrl).toBeDefined();
    expect(uploadRes.body.data.folder).toBe('whatsapp');

    const uploadedUrl = uploadRes.body.data.imageUrl;

    // 2. Locate or create chat
    const chat = await WhatsAppChat.create({
      businessId: businessA._id,
      customerPhone: '919876543210',
      customerName: 'Anjali Sharma',
      lastMessage: 'Send me photo',
      lastMessageAt: new Date(),
      lastMessageDirection: 'INCOMING',
    });

    // 3. Send image message
    const sendRes = await request(app)
      .post(`/api/v1/whatsapp/chats/${chat._id}/messages`)
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        text: 'Here is our special today!',
        messageType: 'image',
        mediaUrl: uploadedUrl,
      });

    expect(sendRes.status).toBe(200);
    expect(sendRes.body.data.message.messageType).toBe('image');
    expect(sendRes.body.data.message.mediaUrl).toBe(uploadedUrl);
    expect(sendRes.body.data.message.text).toBe('Here is our special today!');
  });

  it('7. Preserves and restores Meta WhatsApp connection (Phone ID, Phone No, Token) across re-login/reinstall', async () => {
    // 1. User connects Meta WhatsApp credentials
    const connectRes = await request(app)
      .post('/api/v1/whatsapp/chats/connect')
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        phoneNumberId: '109988776655443',
        phoneNumber: '+91 9709593705',
        wabaId: '444001',
        accessToken: 'EAAB_sample_access_token_xyz',
      });

    expect(connectRes.status).toBe(200);
    expect(connectRes.body.data.phoneNumberId).toBe('109988776655443');
    expect(connectRes.body.data.accessToken).toBe('EAAB_sample_access_token_xyz');

    // 2. Simulate app deleted & re-downloaded: User logs in again (/auth/login)
    // Create new login token
    const newLoginToken = tokenService.generateAccessToken(userA);

    // Verify /api/v1/auth/me returns the connected whatsappSettings
    const meRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${newLoginToken}`);

    expect(meRes.status).toBe(200);
    expect(meRes.body.data.user.whatsappSettings).toBeDefined();
    expect(meRes.body.data.user.whatsappSettings.phoneNumberId).toBe('109988776655443');
    expect(meRes.body.data.user.whatsappSettings.phoneNumber).toBe('+91 9709593705');
    expect(meRes.body.data.user.whatsappSettings.accessToken).toBe('EAAB_sample_access_token_xyz');

    // Connection status restores identity without returning the server token.
    const connRes = await request(app)
      .get('/api/v1/whatsapp/chats/connection')
      .set('Authorization', `Bearer ${newLoginToken}`);

    expect(connRes.status).toBe(200);
    expect(connRes.body.data.connected).toBe(true);
    expect(connRes.body.data.phoneNumberId).toBe('109988776655443');
    expect(connRes.body.data.phoneNumber).toBe('+91 9709593705');
    expect(connRes.body.data.accessToken).toBeUndefined();
    expect(connRes.body.data.hasCustomToken).toBe(true);
  });

  it('8. GET /api/v1/whatsapp/chats returns aggregated latest incoming timestamp and 24h status cleanly', async () => {
    const chat = await WhatsAppChat.create({
      businessId: businessA._id,
      customerPhone: '919700112233',
      customerName: 'Speed Check User',
      lastMessage: 'Old text',
      lastMessageAt: new Date(Date.now() - 60000),
      lastMessageDirection: 'OUTGOING',
      unreadCount: 0,
    });
    const recentIncomingTime = new Date();
    await WhatsAppMessage.create({
      businessId: businessA._id,
      chatId: chat._id,
      customerPhone: '919700112233',
      direction: 'INCOMING',
      text: 'Newest incoming ping',
      status: 'DELIVERED',
      timestamp: recentIncomingTime,
    });

    const listRes = await request(app)
      .get('/api/v1/whatsapp/chats')
      .set('Authorization', `Bearer ${tokenA}`);

    expect(listRes.status).toBe(200);
    expect(listRes.body.data.chats.length).toBe(1);
    expect(listRes.body.data.chats[0].lastMessage).toBe('Newest incoming ping');
    expect(listRes.body.data.chats[0].is24HourWindowActive).toBe(true);
    expect(listRes.body.data.chats[0].lastIncomingAt).toBeDefined();
  });

  it('9. Deduplicates retried/concurrent/multi-entry incoming Meta webhooks so push, socket, and message record fire once', async () => {
    const { Notification } = require('../src/models/Notification');
    const pushNotificationService = require('../src/services/pushNotificationService');
    const socketService = require('../src/services/socketService');
    const whatsappChatService = require('../src/services/whatsappChatService');

    whatsappChatService._processedIncomingMessageIds.clear();
    await Notification.deleteMany({});

    businessA.whatsappSettings = {
      enabled: true,
      phoneNumberId: '1391578214040499',
    };
    businessA.aiChatAgentSettings = { enabled: false };
    await businessA.save();

    const pushSpy = jest
      .spyOn(pushNotificationService, 'sendPushNotificationToBusiness')
      .mockResolvedValue();
    const socketSpy = jest
      .spyOn(socketService, 'emitWhatsAppMessageReceived')
      .mockImplementation(() => {});

    const webhookPayload = {
      object: 'whatsapp_business_account',
      entry: [
        {
          id: 'waba_dedupe_1',
          changes: [
            {
              field: 'messages',
              value: {
                messaging_product: 'whatsapp',
                metadata: {
                  display_phone_number: '919876543210',
                  phone_number_id: '1391578214040499',
                },
                contacts: [{ profile: { name: 'Customer Rohan' }, wa_id: '919811223344' }],
                messages: [
                  {
                    from: '919811223344',
                    id: 'wamid.DUPLICATE_TEST_001',
                    timestamp: '1728640100',
                    text: { body: 'Where is my order?' },
                    type: 'text',
                  },
                  {
                    from: '919811223344',
                    id: 'wamid.DUPLICATE_TEST_001',
                    timestamp: '1728640100',
                    text: { body: 'Where is my order?' },
                    type: 'text',
                  },
                ],
              },
            },
          ],
        },
      ],
    };

    try {
      // Simulate two concurrent webhook deliveries + one later Meta retry
      const [res1, res2] = await Promise.all([
        request(app).post('/api/v1/whatsapp/webhook').send(webhookPayload),
        request(app).post('/api/v1/whatsapp/webhook').send(webhookPayload),
      ]);
      const res3 = await request(app).post('/api/v1/whatsapp/webhook').send(webhookPayload);

      // Even after clearing in-memory cache (simulating server restart / second worker), DB guard drops it
      whatsappChatService._processedIncomingMessageIds.clear();
      const res4 = await request(app).post('/api/v1/whatsapp/webhook').send(webhookPayload);

      expect(res1.status).toBe(200);
      expect(res2.status).toBe(200);
      expect(res3.status).toBe(200);
      expect(res4.status).toBe(200);
      expect(res1.body.processedMessages).toBe(1);

      // Wait briefly for non-blocking Notification.create promise
      await new Promise((r) => setTimeout(r, 80));

      const messages = await WhatsAppMessage.find({
        businessId: businessA._id,
        whatsappMessageId: 'wamid.DUPLICATE_TEST_001',
      });
      expect(messages).toHaveLength(1);

      const chat = await WhatsAppChat.findOne({
        businessId: businessA._id,
        customerPhone: '919811223344',
      });
      expect(chat.unreadCount).toBe(1);

      const notifications = await Notification.find({
        businessId: businessA._id,
        type: 'whatsapp_message',
      });
      expect(notifications).toHaveLength(1);

      expect(socketSpy).toHaveBeenCalledTimes(1);
      expect(socketSpy.mock.calls[0][1].notificationId).toBe(notifications[0]._id.toString());

      expect(pushSpy).toHaveBeenCalledTimes(1);
      expect(pushSpy.mock.calls[0][0].data).toEqual(
        expect.objectContaining({
          type: 'whatsapp_message',
          notificationId: notifications[0]._id.toString(),
          messageId: messages[0]._id.toString(),
          wamid: 'wamid.DUPLICATE_TEST_001',
          whatsappMessageId: 'wamid.DUPLICATE_TEST_001',
          chatId: chat._id.toString(),
        })
      );
    } finally {
      pushSpy.mockRestore();
      socketSpy.mockRestore();
      await Notification.deleteMany({});
    }
  });

  it('10. Rejects MongoDB ObjectIds in startNewChat and filters legacy phantom ObjectId chats in getChats', async () => {
    const fakeObjectId = new mongoose.Types.ObjectId().toString();

    const invalidRes = await request(app)
      .post('/api/v1/whatsapp/chats/new')
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        customerPhone: fakeObjectId,
      });

    expect(invalidRes.status).toBe(400);
    expect(invalidRes.body.error?.code || invalidRes.body.code).toBe('INVALID_PHONE');
    const createdPhantomCount = await WhatsAppChat.countDocuments({ businessId: businessA._id });
    expect(createdPhantomCount).toBe(0);

    // Valid formatted phone number still works
    const validRes = await request(app)
      .post('/api/v1/whatsapp/chats/new')
      .set('Authorization', `Bearer ${tokenA}`)
      .send({
        customerPhone: '+91 98765-43210',
        customerName: 'Valid Customer',
        initialMessage: 'Welcome!',
      });
    expect(validRes.status).toBe(200);
    expect(validRes.body.data.chat.customerPhone).toBe('919876543210');

    // Seed a legacy zero-message stripped-ObjectId phantom chat ('616645726723', 'Conversation started')
    await WhatsAppChat.create({
      businessId: businessA._id,
      customerPhone: '616645726723',
      customerName: 'Customer 6723',
      lastMessage: 'Conversation started',
      lastMessageAt: new Date(),
      lastMessageDirection: 'INCOMING',
      unreadCount: 0,
    });

    const listRes = await request(app)
      .get('/api/v1/whatsapp/chats')
      .set('Authorization', `Bearer ${tokenA}`);

    expect(listRes.status).toBe(200);
    expect(listRes.body.data.chats.map((c) => c.customerPhone)).toEqual(['919876543210']);
    expect(listRes.body.data.total).toBe(1);
  });
});
