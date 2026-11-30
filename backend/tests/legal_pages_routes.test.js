const request = require('supertest');
const app = require('../src/app');

describe('Public Meta legal compliance routes', () => {
  test.each([
    ['/privacy-policy', 'Privacy Policy'],
    ['/terms-of-service', 'Terms of Service'],
    ['/data-deletion', 'User Data Deletion Instructions'],
    ['/privacy-policy.html', 'Privacy Policy'],
  ])('GET %s returns public HTML page for Meta review', async (route, heading) => {
    const res = await request(app).get(route);
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toContain('text/html');
    expect(res.text).toContain(heading);
    expect(res.text).toContain('sooftcode@gmail.com');
  });
});
