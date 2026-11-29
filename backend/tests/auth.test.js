const request = require('supertest');
const app = require('../src/app');
const emailService = require('../src/services/emailService');
require('./setup');

describe('Authentication APIs (/api/v1/auth)', () => {
  const validUser = {
    email: 'restaurant_owner@example.com',
    password: 'SecurePassword@123',
  };

  describe('POST /api/v1/auth/register', () => {
    it('should register a new user successfully and return access & refresh tokens', async () => {
      const res = await request(app)
        .post('/api/v1/auth/register')
        .send(validUser);

      expect(res.status).toBe(201);
      expect(res.body.success).toBe(true);
      expect(res.body.data.user).toBeDefined();
      expect(res.body.data.user.email).toBe(validUser.email);
      expect(res.body.data.user.onboardingCompleted).toBe(false);
      expect(res.body.data.user.onboardingStep).toBe(0);
      expect(res.body.data.user.passwordHash).toBeUndefined();
      expect(res.body.data.accessToken).toBeDefined();
      expect(res.body.data.refreshToken).toBeDefined();
    });

    it('should reject duplicate email registration with 409 Conflict', async () => {
      await request(app).post('/api/v1/auth/register').send(validUser);

      const res = await request(app)
        .post('/api/v1/auth/register')
        .send(validUser);

      expect(res.status).toBe(409);
      expect(res.body.success).toBe(false);
      expect(res.body.error.code).toBe('EMAIL_ALREADY_EXISTS');
    });

    it('should reject invalid email formats with 422 Validation Error', async () => {
      const res = await request(app)
        .post('/api/v1/auth/register')
        .send({
          email: 'not-an-email',
          password: 'SecurePassword@123',
        });

      expect(res.status).toBe(422);
      expect(res.body.success).toBe(false);
      expect(res.body.error.fields.email).toBeDefined();
    });

    it('should reject weak passwords with 422 Validation Error', async () => {
      const res = await request(app)
        .post('/api/v1/auth/register')
        .send({
          email: 'test@example.com',
          password: 'weak',
        });

      expect(res.status).toBe(422);
      expect(res.body.success).toBe(false);
      expect(res.body.error.fields.password).toBeDefined();
    });
  });

  describe('POST /api/v1/auth/login', () => {
    beforeEach(async () => {
      await request(app).post('/api/v1/auth/register').send(validUser);
    });

    it('should log in successfully with correct credentials', async () => {
      const res = await request(app)
        .post('/api/v1/auth/login')
        .send(validUser);

      expect(res.status).toBe(200);
      expect(res.body.success).toBe(true);
      expect(res.body.data.accessToken).toBeDefined();
      expect(res.body.data.refreshToken).toBeDefined();
      expect(res.body.data.user.email).toBe(validUser.email);
      expect(res.body.data.user.passwordHash).toBeUndefined();
    });

    it('should reject login with wrong password', async () => {
      const res = await request(app)
        .post('/api/v1/auth/login')
        .send({
          email: validUser.email,
          password: 'WrongPassword@999',
        });

      expect(res.status).toBe(401);
      expect(res.body.success).toBe(false);
      expect(res.body.error.code).toBe('INVALID_CREDENTIALS');
    });

    it('should reject login for nonexistent user', async () => {
      const res = await request(app)
        .post('/api/v1/auth/login')
        .send({
          email: 'unknown@example.com',
          password: 'SecurePassword@123',
        });

      expect(res.status).toBe(401);
      expect(res.body.success).toBe(false);
    });
  });

  describe('POST /api/v1/auth/refresh & POST /api/v1/auth/logout', () => {
    it('should refresh access token using valid refresh token and rotate refresh token', async () => {
      const registerRes = await request(app)
        .post('/api/v1/auth/register')
        .send(validUser);

      const refreshToken = registerRes.body.data.refreshToken;

      const refreshRes = await request(app)
        .post('/api/v1/auth/refresh')
        .send({ refreshToken });

      expect(refreshRes.status).toBe(200);
      expect(refreshRes.body.success).toBe(true);
      expect(refreshRes.body.data.accessToken).toBeDefined();
      expect(refreshRes.body.data.refreshToken).toBeDefined();

      // Old refresh token must now be revoked
      const reuseRes = await request(app)
        .post('/api/v1/auth/refresh')
        .send({ refreshToken });

      expect(reuseRes.status).toBe(401);
      expect(reuseRes.body.error.code).toBe('REVOKED_REFRESH_TOKEN');
    });

    it('should revoke refresh token on logout', async () => {
      const registerRes = await request(app)
        .post('/api/v1/auth/register')
        .send(validUser);

      const refreshToken = registerRes.body.data.refreshToken;

      const logoutRes = await request(app)
        .post('/api/v1/auth/logout')
        .send({ refreshToken });

      expect(logoutRes.status).toBe(200);

      // Attempting to refresh with logged-out token should fail
      const refreshRes = await request(app)
        .post('/api/v1/auth/refresh')
        .send({ refreshToken });

      expect(refreshRes.status).toBe(401);
    });
  });

  describe('GET /api/v1/auth/me', () => {
    it('should return current user information when authenticated', async () => {
      const registerRes = await request(app)
        .post('/api/v1/auth/register')
        .send(validUser);

      const token = registerRes.body.data.accessToken;

      const meRes = await request(app)
        .get('/api/v1/auth/me')
        .set('Authorization', `Bearer ${token}`);

      expect(meRes.status).toBe(200);
      expect(meRes.body.success).toBe(true);
      expect(meRes.body.data.user.email).toBe(validUser.email);
      expect(meRes.body.data.business).toBeDefined();
    });

    it('should reject unauthorized requests without token', async () => {
      const meRes = await request(app).get('/api/v1/auth/me');
      expect(meRes.status).toBe(401);
      expect(meRes.body.success).toBe(false);
    });
  });

  describe('POST /api/v1/auth/reset-password', () => {
    it('should reset password successfully and allow login with new password', async () => {
      await request(app)
        .post('/api/v1/auth/register')
        .send(validUser);

      const resetRes = await request(app)
        .post('/api/v1/auth/reset-password')
        .send({
          email: validUser.email,
          newPassword: 'BrandNewPassword@2026',
        });

      expect(resetRes.status).toBe(200);
      expect(resetRes.body.success).toBe(true);

      // Old password should fail
      const oldLoginRes = await request(app)
        .post('/api/v1/auth/login')
        .send({
          email: validUser.email,
          password: validUser.password,
        });
      expect(oldLoginRes.status).toBe(401);

      // New password should succeed
      const newLoginRes = await request(app)
        .post('/api/v1/auth/login')
        .send({
          email: validUser.email,
          password: 'BrandNewPassword@2026',
        });
      expect(newLoginRes.status).toBe(200);
      expect(newLoginRes.body.data.accessToken).toBeDefined();
    });

    it('should reject reset password for nonexistent user', async () => {
      const resetRes = await request(app)
        .post('/api/v1/auth/reset-password')
        .send({
          email: 'unknown_user_999@test.com',
          newPassword: 'BrandNewPassword@2026',
        });

      expect(resetRes.status).toBe(404);
      expect(resetRes.body.success).toBe(false);
    });
  });

  describe('Email OTP endpoints (/api/v1/auth/send-email-otp & /verify-email-otp)', () => {
    afterEach(() => {
      jest.restoreAllMocks();
    });

    it('should send OTP email and verify the issued OTP code', async () => {
      let capturedPayload = null;
      jest.spyOn(emailService, 'sendOtpEmail').mockImplementation(async (payload) => {
        capturedPayload = payload;
        return {
          sent: true,
          messageId: 'mock-msg-id-123',
          sender: 'sooftcode@gmail.com',
          recipient: payload.to,
        };
      });

      const sendRes = await request(app)
        .post('/api/v1/auth/send-email-otp')
        .send({ email: 'Owner.Test@Example.com', purpose: 'signup' });

      expect(sendRes.status).toBe(200);
      expect(sendRes.body.success).toBe(true);
      expect(sendRes.body.data.emailSent).toBe(true);
      expect(sendRes.body.data.sender).toBe('sooftcode@gmail.com');
      expect(sendRes.body.data.email).toBe('owner.test@example.com');
      expect(capturedPayload).toBeTruthy();
      expect(capturedPayload.otp).toMatch(/^\d{4}$/);

      // Wrong code should fail (using 0000 which is outside 1000..9999 and not master test PIN)
      const badVerifyRes = await request(app)
        .post('/api/v1/auth/verify-email-otp')
        .send({ email: 'owner.test@example.com', otp: '0000', purpose: 'signup' });

      expect(badVerifyRes.status).toBe(401);
      expect(badVerifyRes.body.success).toBe(false);
      expect(badVerifyRes.body.error.code).toBe('INVALID_OTP');

      // Issued code should verify cleanly
      const verifyRes = await request(app)
        .post('/api/v1/auth/verify-email-otp')
        .send({ email: 'owner.test@example.com', otp: capturedPayload.otp, purpose: 'signup' });

      expect(verifyRes.status).toBe(200);
      expect(verifyRes.body.success).toBe(true);
      expect(verifyRes.body.data.verified).toBe(true);
    });

    it('should return 502 EMAIL_OTP_DISPATCH_FAILED when SMTP delivery fails', async () => {
      jest.spyOn(emailService, 'sendOtpEmail').mockResolvedValue({
        sent: false,
        sender: 'sooftcode@gmail.com',
        recipient: 'fail_delivery@example.com',
        error: '535 Username and Password not accepted',
      });

      const sendRes = await request(app)
        .post('/api/v1/auth/send-email-otp')
        .send({ email: 'fail_delivery@example.com', purpose: 'forgot_password' });

      expect(sendRes.status).toBe(502);
      expect(sendRes.body.success).toBe(false);
      expect(sendRes.body.emailSent).toBe(false);
      expect(sendRes.body.error.code).toBe('EMAIL_OTP_DISPATCH_FAILED');
    });

    it('should reject invalid email format with 422 validation error', async () => {
      const res = await request(app)
        .post('/api/v1/auth/send-email-otp')
        .send({ email: 'invalid-email' });

      expect(res.status).toBe(422);
      expect(res.body.success).toBe(false);
    });

    it('should reject expired OTP after 5 minutes', async () => {
      let capturedOtp = null;
      jest.spyOn(emailService, 'sendOtpEmail').mockImplementation(async (payload) => {
        capturedOtp = payload.otp;
        return {
          sent: true,
          messageId: 'mock-msg-expiry',
          sender: 'sooftcode@gmail.com',
          recipient: payload.to,
        };
      });

      const startMs = Date.now();
      const nowSpy = jest.spyOn(Date, 'now').mockReturnValue(startMs);

      const sendRes = await request(app)
        .post('/api/v1/auth/send-email-otp')
        .send({ email: 'expiry_test@example.com', purpose: 'signup' });
      expect(sendRes.status).toBe(200);

      // Advance clock by 6 minutes
      nowSpy.mockReturnValue(startMs + 6 * 60 * 1000);

      const verifyRes = await request(app)
        .post('/api/v1/auth/verify-email-otp')
        .send({ email: 'expiry_test@example.com', otp: capturedOtp, purpose: 'signup' });

      expect(verifyRes.status).toBe(401);
      expect(verifyRes.body.success).toBe(false);
      expect(verifyRes.body.error.code).toBe('OTP_EXPIRED');
    });

    it('should build enhanced OTP email HTML with split digit tiles, CID logo, and escaped recipient', () => {
      const tpl = emailService.buildOtpEmailTemplate({
        otp: '4829',
        recipientEmail: '<script>alert(1)</script>@example.com',
        purpose: 'forgot_password',
        senderEmail: 'sooftcode@gmail.com',
      });

      expect(tpl.subject).toBe('4829 is your Apna POS password reset OTP');
      expect(tpl.html).toContain('Reset Your Apna POS Password');
      expect(tpl.html).toContain('sooftcode@gmail.com');
      expect(tpl.html).toContain('&lt;script&gt;alert(1)&lt;/script&gt;@example.com');
      expect(tpl.html).not.toContain('<script>alert(1)</script>');
      expect(tpl.html).toContain('cid:apna_pos_logo');
      expect(tpl.attachments.length).toBe(1);
      expect(tpl.attachments[0].cid).toBe('apna_pos_logo');
      expect(tpl.attachments[0].path).toMatch(/public[\\/]apna_pos_logo\.png$/);
      expect(tpl.html).toContain('>4<');
      expect(tpl.html).toContain('>8<');
      expect(tpl.html).toContain('>2<');
      expect(tpl.html).toContain('>9<');
    });
  });

  describe('Registration -> onboarding profile tenant linkage', () => {
    it('should return linked businessId on register, accept matching X-Business-ID on PATCH /onboarding/profile, and reject mismatched X-Business-ID with 403', async () => {
      const registerA = await request(app)
        .post('/api/v1/auth/register')
        .send({
          name: 'Owner A',
          email: 'owner_a_onboarding@test.com',
          password: 'Password@123',
        });

      expect(registerA.status).toBe(201);
      const tokenA = registerA.body.data.accessToken;
      const bizIdA = registerA.body.data.businessId;
      expect(bizIdA).toBeTruthy();
      expect(registerA.body.data.user.businessId).toBe(bizIdA);
      expect(registerA.body.data.business._id).toBe(bizIdA);

      const registerB = await request(app)
        .post('/api/v1/auth/register')
        .send({
          name: 'Owner B',
          email: 'owner_b_onboarding@test.com',
          password: 'Password@123',
        });

      expect(registerB.status).toBe(201);
      const tokenB = registerB.body.data.accessToken;
      const bizIdB = registerB.body.data.businessId;
      expect(bizIdB).toBeTruthy();
      expect(bizIdB).not.toBe(bizIdA);

      // Mismatched stale X-Business-ID (e.g. previous account's businessId) must still return 403
      const mismatchRes = await request(app)
        .patch('/api/v1/onboarding/profile')
        .set('Authorization', `Bearer ${tokenB}`)
        .set('X-Business-ID', bizIdA)
        .send({
          name: 'Owner B',
          phone: '9016646418',
          companyName: 'Punjab Grill',
        });

      expect(mismatchRes.status).toBe(403);
      expect(mismatchRes.body.error.code).toBe('TENANT_MISMATCH_FORBIDDEN');
      expect(mismatchRes.body.error.message).toBe(
        'Access denied: You do not have permission to access resources belonging to this business',
      );

      // Matching businessId succeeds
      const matchingRes = await request(app)
        .patch('/api/v1/onboarding/profile')
        .set('Authorization', `Bearer ${tokenB}`)
        .set('X-Business-ID', bizIdB)
        .send({
          name: 'Owner B',
          phone: '9016646418',
          companyName: 'Punjab Grill',
        });

      expect(matchingRes.status).toBe(200);
      expect(matchingRes.body.success).toBe(true);
      expect(matchingRes.body.data.business.id).toBe(bizIdB);
    });
  });
});

