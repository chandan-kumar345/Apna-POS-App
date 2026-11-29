const request = require('supertest');
const app = require('../src/app');
const storageService = require('../src/utils/storageService');
const Business = require('../src/models/Business');
const User = require('../src/models/User');
const Product = require('../src/models/Product');
require('./setup');

describe('Product Image Upload & Edit Product Flow', () => {
  let token;
  let businessId;
  let uploadSpy;

  beforeEach(async () => {
    uploadSpy = jest
      .spyOn(storageService, 'uploadImage')
      .mockImplementation(async (_buffer, originalName, _mimeType, folder) => {
        return `https://cdn.example.com/${folder}/${originalName}`;
      });

    const registration = await request(app)
      .post('/api/v1/auth/register')
      .send({
        email: 'upload_edit_owner@example.com',
        password: 'Password@123',
        companyName: 'Punjab Grill Test',
      });
    token = registration.body.data.accessToken;
    const user = await User.findOne({ email: 'upload_edit_owner@example.com' });
    const business = await Business.findOne({ ownerId: user._id });
    businessId = String(business._id);
  });

  afterEach(() => {
    uploadSpy.mockRestore();
  });

  test('POST /upload/image accepts image filenames even when client sends application/octet-stream', async () => {
    const fakeJpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);

    const res = await request(app)
      .post('/api/v1/upload/image?folder=products')
      .set('Authorization', `Bearer ${token}`)
      .attach('image', fakeJpeg, {
        filename: 'paneer_tikka.jpg',
        contentType: 'application/octet-stream',
      });

    expect(res.status).toBe(201);
    expect(res.body.success).toBe(true);
    expect(res.body.data.folder).toBe('products');
    expect(res.body.data.imageUrl).toBe('https://cdn.example.com/products/paneer_tikka.jpg');
  });

  test('POST /upload/image preserves categories folder and rejects non-image extensions', async () => {
    const fakePng = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

    const okRes = await request(app)
      .post('/api/v1/upload/image?folder=categories')
      .set('Authorization', `Bearer ${token}`)
      .attach('image', fakePng, {
        filename: 'starters.png',
        contentType: 'image/png',
      });

    expect(okRes.status).toBe(201);
    expect(okRes.body.data.folder).toBe('categories');

    const badRes = await request(app)
      .post('/api/v1/upload/image?folder=products')
      .set('Authorization', `Bearer ${token}`)
      .attach('image', Buffer.from('not an image'), {
        filename: 'payload.txt',
        contentType: 'text/plain',
      });

    expect(badRes.status).toBe(400);
  });

  test('POST /upload/images uploads multiple product images concurrently', async () => {
    const fakeJpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0]);
    const fakePng = Buffer.from([0x89, 0x50, 0x4e, 0x47]);

    const res = await request(app)
      .post('/api/v1/upload/images?folder=products')
      .set('Authorization', `Bearer ${token}`)
      .attach('images', fakeJpeg, { filename: 'one.jpg', contentType: 'image/jpeg' })
      .attach('images', fakePng, { filename: 'two.png', contentType: 'image/png' });

    expect(res.status).toBe(201);
    expect(res.body.data.imageUrls).toEqual([
      'https://cdn.example.com/products/one.jpg',
      'https://cdn.example.com/products/two.png',
    ]);
  });

  test('PUT /products/:id updates images cleanly when editing an existing product', async () => {
    const created = await Product.create({
      businessId,
      productId: 'PRD-1001',
      name: 'Dal Makhani',
      category: 'Main Course',
      price: 240,
      image: '',
      images: [],
    });

    const editRes = await request(app)
      .put(`/api/v1/products/${created._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({
        id: String(created._id),
        productId: 'PRD-1001',
        name: 'Dal Makhani',
        category: 'Main Course',
        price: 240,
        imageUrl: 'https://cdn.example.com/products/dal-1.jpg',
        image: 'https://cdn.example.com/products/dal-1.jpg',
        images: [
          'https://cdn.example.com/products/dal-1.jpg',
          'https://cdn.example.com/products/dal-2.jpg',
        ],
      });

    expect(editRes.status).toBe(200);
    expect(editRes.body.data.product.image).toBe('https://cdn.example.com/products/dal-1.jpg');
    expect(editRes.body.data.product.images).toEqual([
      'https://cdn.example.com/products/dal-1.jpg',
      'https://cdn.example.com/products/dal-2.jpg',
    ]);
  });
});
