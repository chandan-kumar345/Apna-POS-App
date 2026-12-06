jest.mock('../src/services/chotu/geminiCommandEngine', () => ({
  isConfigured: () => false,
  parseCommandWithGemini: jest.fn(async () => null),
}));

const request = require('supertest');
const app = require('../src/app');
const Table = require('../src/models/Table');
const Product = require('../src/models/Product');
const Session = require('../src/models/ChotuAgentSession');
const Turn = require('../src/models/ChotuAgentTurn');
const Lock = require('../src/models/ChotuAgentLock');
const { normalizeSpokenText } = require('../src/services/chotu/speechProvider');
const AICommandEngine = require('../src/services/chotu/aiCommandEngine');
const GeminiCommandEngine = require('../src/services/chotu/geminiCommandEngine');
require('./setup');

describe('Chotu KOT, Settle & Fast Path Upgrades', () => {
  let token;
  let businessId;

  beforeAll(async () => {
    process.env.CHOTU_AGENT_ENABLED = 'true';
    await Promise.all([Session.init(), Turn.init(), Lock.init()]);
  });

  afterAll(() => {
    delete process.env.CHOTU_AGENT_ENABLED;
  });

  beforeEach(async () => {
    GeminiCommandEngine.parseCommandWithGemini.mockClear();
    const res = await request(app)
      .post('/api/v1/auth/register')
      .send({
        email: `chotu_fast_${Date.now()}_${Math.random()}@example.com`,
        password: 'Password@123',
        restaurantName: 'Chotu Fast Kitchen',
      });
    token = res.body.data.accessToken;
    await require('./helpers/grantBusinessAccess')(token);
    const me = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${token}`);
    businessId = me.body.data.business.id || me.body.data.business._id;
    await Table.create({ businessId, tableNumber: 5, name: 'T-5' });
    await Product.create({
      businessId,
      name: 'Butter Naan',
      category: 'Breads',
      price: 40,
      stock: 50,
      taxPercentage: 5,
      aliases: ['naan'],
    });
  });

  describe('Phonetic & Hindi STT normalization for KOT & Settle', () => {
    it.each([
      ['kot nikal do', 'kot nikal do'],
      ['coat nikal do', 'kot nikal do'],
      ['caught print karo', 'kot print karo'],
      ['key o t bhej do', 'kot bhej do'],
      ['केओटी निकाल दो', 'kot nikal do'],
      ['कॉट प्रिंट करो', 'kot print kar do'],
      ['setal kar do', 'settle kar do'],
      ['satel karo', 'settle karo'],
      ['सैटल कर दो', 'settle kar do'],
    ])('normalizes "%s" -> "%s"', (spoken, expected) => {
      expect(normalizeSpokenText(spoken).toLowerCase()).toBe(expected);
    });

    it('does not corrupt menu words like chocolate shake', () => {
      expect(normalizeSpokenText('2 chocolate shake laga do').toLowerCase()).toBe(
        '2 chocolate shake laga do',
      );
    });
  });

  describe('AICommandEngine classification for KOT & Settle', () => {
    it('classifies KOT variants as SEND_KOT rather than REMOVE_ITEM', () => {
      for (const phrase of [
        'kot nikal do',
        'coat nikal do',
        'table 4 ka kot',
        'kitchen slip print karo',
        'केओटी निकाल दो',
      ]) {
        const parsed = AICommandEngine.parseCommand({
          text: phrase,
          availableProducts: [],
          currentTableContext: '5',
        });
        expect(parsed.intent).toBe('SEND_KOT');
      }
    });

    it('classifies Hinglish settle variants as COMPLETE_ORDER with method extraction', () => {
      const pending = AICommandEngine.parseCommand({
        text: 'setal kar do',
        availableProducts: [],
        currentTableContext: '5',
      });
      expect(pending.intent).toBe('COMPLETE_ORDER');
      expect(pending.payment_confirmed).toBe(false);

      const confirmedUpi = AICommandEngine.parseCommand({
        text: 'UPI mil gaya khata band karo',
        availableProducts: [],
        currentTableContext: '5',
      });
      expect(confirmedUpi.intent).toBe('COMPLETE_ORDER');
      expect(confirmedUpi.payment_method).toBe('upi');
      expect(confirmedUpi.payment_confirmed).toBe(true);
    });
  });

  describe('Agent turn fast paths & KOT/Settle workflow (/api/v1/chotu/agent/turn)', () => {
    it('executes add -> coat nikal do -> satel -> cash mil gaya without calling Gemini', async () => {
      const sessionId = `fast_kot_settle_${Date.now()}`;
      const turn = async (text, i) =>
        request(app)
          .post('/api/v1/chotu/agent/turn')
          .set('Authorization', `Bearer ${token}`)
          .send({
            sessionId,
            requestId: `${sessionId}_${i}`,
            currentTableContext: '5',
            text,
          });

      const add = await turn('Table 5 pe 2 butter naan laga do', 1);
      expect(add.status).toBe(200);
      expect(add.body.data.status).toBe('completed');

      const kot = await turn('coat nikal do', 2);
      expect(kot.status).toBe(200);
      expect(kot.body.data.intent).toBe('SEND_KOT');
      expect(kot.body.data.status).toBe('completed');
      expect(kot.body.data.steps).toEqual(['send_kot']);
      expect(kot.body.data.printJobs).toHaveLength(1);

      const unconfirmedSettle = await turn('satel kar do', 3);
      expect(unconfirmedSettle.status).toBe(200);
      expect(unconfirmedSettle.body.data.intent).toBe('COMPLETE_ORDER');
      expect(unconfirmedSettle.body.data.status).toBe('needs_confirmation');

      const settled = await turn('cash mil gaya settle kar do', 4);
      expect(settled.status).toBe(200);
      expect(settled.body.data.intent).toBe('COMPLETE_ORDER');
      expect(settled.body.data.status).toBe('completed');
      expect(settled.body.data.order.isPaid).toBe(true);

      expect(GeminiCommandEngine.parseCommandWithGemini).not.toHaveBeenCalled();
    });
  });
});
