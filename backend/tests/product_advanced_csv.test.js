const request = require('supertest');
const app = require('../src/app');
const Business = require('../src/models/Business');
const User = require('../src/models/User');
const Product = require('../src/models/Product');
require('./setup');

describe('Advanced Menu CSV Bulk Import & Product Addons API', () => {
  let token;
  let businessId;

  beforeEach(async () => {
    const registration = await request(app)
      .post('/api/v1/auth/register')
      .send({
        email: 'csv_owner@example.com',
        password: 'Password@123',
        companyName: 'CSV Test Kitchen',
      });
    token = registration.body.data.accessToken;
    const user = await User.findOne({ email: 'csv_owner@example.com' });
    const business = await Business.findOne({ ownerId: user._id });
    businessId = String(business._id);
  });

  test('bulkImport stores images, videoUrl, item addons, and variant-wise addons and exposes them on products & storefront', async () => {
    const payload = {
      items: [
        {
          productId: 'PRD-CSV-PIZZA-1',
          name: 'Margherita Pizza',
          category: 'Pizza',
          price: 199,
          itemType: 'Veg',
          imageUrl: 'https://cdn.example.com/pizza-1.jpg',
          images: [
            'https://cdn.example.com/pizza-1.jpg',
            'https://cdn.example.com/pizza-2.jpg',
          ],
          videoUrl: 'https://cdn.example.com/pizza.mp4',
          addons: [
            { name: 'Oregano Dip', price: 20, imageUrl: 'https://cdn.example.com/oregano.jpg' },
            { name: 'Chilli Flakes', price: 15 },
          ],
          variants: [
            {
              name: 'Regular',
              price: 199,
              addons: [
                { name: 'Extra Cheese', price: 40 },
                { name: 'Black Olives', price: 30 },
              ],
            },
            {
              name: 'Large',
              price: 399,
              addons: [
                { name: 'Extra Cheese', price: 80 },
                { name: 'Truffle Oil', price: 90 },
              ],
            },
          ],
        },
      ],
    };

    const importRes = await request(app)
      .post('/api/v1/products/bulk')
      .set('Authorization', `Bearer ${token}`)
      .send(payload);

    expect(importRes.status).toBe(200);
    expect(importRes.body.data.importedCount).toBe(1);

    const saved = await Product.findOne({ businessId, name: 'Margherita Pizza' }).lean();
    expect(saved.image).toBe('https://cdn.example.com/pizza-1.jpg');
    expect(saved.images).toEqual([
      'https://cdn.example.com/pizza-1.jpg',
      'https://cdn.example.com/pizza-2.jpg',
    ]);
    expect(saved.videoUrl).toBe('https://cdn.example.com/pizza.mp4');
    expect(saved.addons).toHaveLength(2);
    expect(saved.addons[0]).toMatchObject({
      name: 'Oregano Dip',
      price: 20,
      imageUrl: 'https://cdn.example.com/oregano.jpg',
    });
    expect(saved.variants[0].addons).toHaveLength(2);
    expect(saved.variants[0].addons[0]).toMatchObject({ name: 'Extra Cheese', price: 40 });
    expect(saved.variants[1].addons[1]).toMatchObject({ name: 'Truffle Oil', price: 90 });

    const storefrontRes = await request(app).get(`/api/v1/storefront/${businessId}`);
    expect(storefrontRes.status).toBe(200);
    const sfProduct = storefrontRes.body.data.products.find((p) => p.name === 'Margherita Pizza');
    expect(sfProduct.videoUrl).toBe('https://cdn.example.com/pizza.mp4');
    expect(sfProduct.addons).toHaveLength(2);
    expect(sfProduct.variants[1].addons[1].name).toBe('Truffle Oil');
  });

  test('bulk re-import without media/addons preserves existing images, videoUrl, and item addons', async () => {
    await request(app)
      .post('/api/v1/products/bulk')
      .set('Authorization', `Bearer ${token}`)
      .send({
        items: [
          {
            name: 'Shahi Paneer',
            category: 'Main Course',
            price: 230,
            imageUrl: 'https://cdn.example.com/paneer.jpg',
            videoUrl: 'https://cdn.example.com/paneer.mp4',
            addons: [{ name: 'Extra Gravy', price: 40 }],
          },
        ],
      });

    const reimportRes = await request(app)
      .post('/api/v1/products/bulk')
      .set('Authorization', `Bearer ${token}`)
      .send({
        items: [
          {
            name: 'Shahi Paneer',
            category: 'Main Course',
            price: 250,
            imageUrl: '',
            images: [],
            videoUrl: '',
            addons: [],
          },
        ],
      });

    expect(reimportRes.status).toBe(200);
    const saved = await Product.findOne({ businessId, name: 'Shahi Paneer' }).lean();
    expect(saved.price).toBe(250);
    expect(saved.image).toBe('https://cdn.example.com/paneer.jpg');
    expect(saved.videoUrl).toBe('https://cdn.example.com/paneer.mp4');
    expect(saved.addons).toHaveLength(1);
    expect(saved.addons[0].name).toBe('Extra Gravy');
  });

  test('POST /products validates item & variant addons via Joi schema', async () => {
    const validRes = await request(app)
      .post('/api/v1/products')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Cold Coffee',
        category: 'Beverages',
        price: 120,
        videoUrl: 'https://youtu.be/coffee',
        addons: [{ name: 'Whipped Cream', price: 30 }],
        variants: [{ name: 'Large', price: 160, addons: [{ name: 'Double Espresso', price: 45 }] }],
      });

    expect(validRes.status).toBe(201);
    expect(validRes.body.data.product.variants[0].addons[0].name).toBe('Double Espresso');

    const badRes = await request(app)
      .post('/api/v1/products')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Bad Coffee',
        category: 'Beverages',
        price: 120,
        addons: [{ name: 'Invalid Price', price: -5 }],
      });

    expect(badRes.status).toBe(422);
  });
});
