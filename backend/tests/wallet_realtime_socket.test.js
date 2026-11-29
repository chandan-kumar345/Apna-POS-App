const mongoose = require('mongoose');
require('./setup');
const walletService = require('../src/services/walletService');
const socketService = require('../src/services/socketService');

describe('Wallet real-time socket broadcasts', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('emits wallet:updated on recharge, atomic deduction, and refund', async () => {
    const businessId = new mongoose.Types.ObjectId();
    const broadcastSpy = jest
      .spyOn(socketService, 'broadcastToBusiness')
      .mockImplementation(() => {});

    // 1. Recharge emits CREDIT update
    await walletService.rechargeWallet({
      businessId,
      amount: 50,
      referenceId: 'REC-RT-1',
      description: 'Top-up',
    });

    expect(broadcastSpy).toHaveBeenCalledWith(
      expect.anything(),
      'wallet:updated',
      expect.objectContaining({
        businessId: businessId.toString(),
        balance: 150,
        type: 'CREDIT',
        category: 'RECHARGE',
        amount: 50,
      })
    );

    // 2. Deduction emits DEBIT update
    await walletService.deductWalletAtomic({
      businessId,
      amount: 2,
      referenceType: 'EBILL',
      referenceId: 'EB-RT-1',
      idempotencyKey: 'idem_rt_1',
      description: 'eBill deduction',
    });

    expect(broadcastSpy).toHaveBeenLastCalledWith(
      expect.anything(),
      'wallet:updated',
      expect.objectContaining({
        businessId: businessId.toString(),
        balance: 148,
        type: 'DEBIT',
        category: 'EBILL',
        amount: 2,
      })
    );

    // 3. Refund emits CREDIT refund update
    await walletService.refundWalletAtomic({
      businessId,
      amount: 2,
      referenceType: 'EBILL',
      referenceId: 'EB-RT-1',
      description: 'Refund',
    });

    expect(broadcastSpy).toHaveBeenLastCalledWith(
      expect.anything(),
      'wallet:updated',
      expect.objectContaining({
        businessId: businessId.toString(),
        balance: 150,
        type: 'CREDIT',
        category: 'REFUND',
        amount: 2,
      })
    );
  });
});
