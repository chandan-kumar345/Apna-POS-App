const mongoose = require('mongoose');
const Table = require('../models/Table');
const Business = require('../models/Business');
const Order = require('../models/Order');
const Cart = require('../models/Cart');
const ApiError = require('../utils/ApiError');
const socketService = require('./socketService');

class TableService {
  async getTables(businessId) {
    let tables = await Table.find({ businessId }).sort({ position: 1, tableNumber: 1, createdAt: 1 });

    const business = await Business.findById(businessId);
    const configuredCount = business?.orderSettings?.tableCount && business.orderSettings.tableCount > 0
      ? business.orderSettings.tableCount
      : 12;

    // Seed default clean tables if empty
    if (tables.length === 0) {
      const defaultTables = [];
      for (let i = 1; i <= configuredCount; i++) {
        defaultTables.push({
          businessId,
          tableNumber: i,
          position: i,
          name: `T-${i}`,
          floor: i <= 8 ? 'Ground Floor' : '1st Floor',
          capacity: i <= 4 ? 2 : i <= 8 ? 4 : 6,
          status: 'free',
        });
      }
      tables = await Table.insertMany(defaultTables);
    } else if (tables.length < configuredCount) {
      // If user configured more tables than currently in DB, seamlessly create the missing ones
      const existingMax = tables.length > 0 ? (tables[tables.length - 1].tableNumber || tables.length) : 0;
      let maxNum = existingMax;
      const additionalTables = [];
      for (let i = tables.length + 1; i <= configuredCount; i++) {
        maxNum++;
        additionalTables.push({
          businessId,
          tableNumber: maxNum,
          position: maxNum,
          name: `T-${maxNum}`,
          floor: maxNum <= 8 ? 'Ground Floor' : '1st Floor',
          capacity: maxNum <= 4 ? 2 : maxNum <= 8 ? 4 : 6,
          status: 'free',
        });
      }
      if (additionalTables.length > 0) {
        await Table.insertMany(additionalTables);
        tables = await Table.find({ businessId }).sort({ position: 1, tableNumber: 1, createdAt: 1 });
      }
    }

    // Fetch active uncompleted orders and active carts for this business to provide authoritative multi-device table state
    const [activeOrders, activeCarts] = await Promise.all([
      Order.find({
        businessId,
        status: { $in: ['pending', 'preparing'] },
        orderType: 'dineIn',
      }).lean(),
      Cart.find({
        businessId,
        orderType: 'dineIn',
        'items.0': { $exists: true },
      }).lean(),
    ]);

    const enrichedTables = tables.map((t) => {
      const tJson = t.toJSON();
      const tNumStr = t.tableNumber.toString();
      const tName = (t.name || `T-${tNumStr}`).trim().toLowerCase();
      const tNumClean = `t-${tNumStr}`.toLowerCase();

      // Check for active Running KOT order for this table
      const activeOrder = activeOrders.find((o) => {
        const oTbl = (o.tableNumber || '').trim().toLowerCase();
        return oTbl === tName || oTbl === tNumStr || oTbl === tNumClean || oTbl === t._id.toString();
      });

      // Check for active uncompleted Cart for this table
      const activeCart = activeCarts.find((c) => {
        const cTbl = (c.tableNumber || '').trim().toLowerCase();
        return cTbl === tName || cTbl === tNumStr || cTbl === tNumClean;
      });

      let effectiveStatus = t.status || 'free';
      if (activeOrder) {
        effectiveStatus = 'runningKot';
      } else if (activeCart && activeCart.items && activeCart.items.length > 0) {
        if (effectiveStatus !== 'reserved') {
          effectiveStatus = 'occupied';
        }
      }

      const finalOccupiedSince = effectiveStatus === 'free'
        ? null
        : (tJson.occupiedSince || activeOrder?.createdAt || null);

      return {
        ...tJson,
        status: effectiveStatus,
        occupiedSince: finalOccupiedSince,
        ...(effectiveStatus === 'free'
          ? {
              currentOrderId: null,
              currentOrderNumber: null,
              currentOrderTotal: 0,
              activeItemCount: 0,
            }
          : {}),
        activeOrder: activeOrder
          ? {
              id: activeOrder._id.toString(),
              orderNumber: activeOrder.orderNumber,
              status: activeOrder.status,
              totalAmount: activeOrder.totalAmount,
              itemCount: activeOrder.items ? activeOrder.items.length : 0,
              items: activeOrder.items || [],
              createdAt: activeOrder.createdAt,
            }
          : null,
        cart: activeCart
          ? {
              itemCount: activeCart.itemCount || (activeCart.items ? activeCart.items.length : 0),
              totalAmount: activeCart.subtotal || 0,
              items: activeCart.items || [],
            }
          : null,
      };
    });

    return enrichedTables;
  }

  /**
   * Sync table count when user changes tableCount in onboarding or business settings
   */
  async syncBusinessTableCount(businessId, targetCount) {
    const count = Math.max(0, parseInt(targetCount, 10) || 0);
    if (count <= 0) return await Table.find({ businessId }).sort({ tableNumber: 1 });

    let existingTables = await Table.find({ businessId }).sort({ tableNumber: 1 });
    const currentCount = existingTables.length;

    if (currentCount < count) {
      // Add missing tables
      let maxNum = currentCount > 0 ? (existingTables[existingTables.length - 1].tableNumber || currentCount) : 0;
      const newTables = [];
      for (let i = currentCount + 1; i <= count; i++) {
        maxNum++;
        newTables.push({
          businessId,
          tableNumber: maxNum,
          name: `T-${maxNum}`,
          floor: maxNum <= 8 ? 'Ground Floor' : '1st Floor',
          capacity: maxNum <= 4 ? 2 : maxNum <= 8 ? 4 : 6,
          status: 'free',
        });
      }
      if (newTables.length > 0) {
        await Table.insertMany(newTables);
      }
    } else if (currentCount > count) {
      // Remove excess tables only if they are free (no running orders)
      const excess = currentCount - count;
      const freeExcess = existingTables
        .slice(count)
        .filter((t) => t.status === 'free');
      
      const idsToDelete = freeExcess.slice(0, excess).map((t) => t._id);
      if (idsToDelete.length > 0) {
        await Table.deleteMany({ _id: { $in: idsToDelete }, businessId });
      }
    }

    // Update orderSettings.tableCount on Business model
    await Business.findByIdAndUpdate(businessId, {
      $set: { 'orderSettings.tableCount': count },
    });

    const updatedTables = await this.getTables(businessId);
    socketService.emitTablesBatchUpdated(businessId, updatedTables);
    return updatedTables;
  }

  /**
   * Helper to enrich a single table doc with live activeOrder and cart state
   */
  async enrichTableDoc(businessId, tableDoc) {
    if (!tableDoc) return null;
    const tJson = typeof tableDoc.toJSON === 'function' ? tableDoc.toJSON() : { ...tableDoc };
    const tNumStr = (tJson.tableNumber || '').toString();
    const tName = (tJson.name || `T-${tNumStr}`).trim().toLowerCase();
    const tNumClean = `t-${tNumStr}`.toLowerCase();
    const tableIdStr = (tJson.id || tJson._id || '').toString();

    const [activeOrder, activeCart] = await Promise.all([
      Order.findOne({
        businessId,
        status: { $in: ['pending', 'preparing'] },
        orderType: 'dineIn',
        $or: [
          { tableNumber: { $regex: new RegExp(`^${tName}$`, 'i') } },
          { tableNumber: tNumStr },
          { tableNumber: { $regex: new RegExp(`^${tNumClean}$`, 'i') } },
          { tableNumber: tableIdStr },
        ],
      }).lean(),
      Cart.findOne({
        businessId,
        orderType: 'dineIn',
        'items.0': { $exists: true },
        $or: [
          { tableNumber: { $regex: new RegExp(`^${tName}$`, 'i') } },
          { tableNumber: tNumStr },
          { tableNumber: { $regex: new RegExp(`^${tNumClean}$`, 'i') } },
        ],
      }).lean(),
    ]);

    let effectiveStatus = tJson.status || 'free';
    if (activeOrder) {
      effectiveStatus = 'runningKot';
    } else if (activeCart && activeCart.items && activeCart.items.length > 0) {
      if (effectiveStatus !== 'reserved') {
        effectiveStatus = 'occupied';
      }
    }

    const finalOccupiedSince = effectiveStatus === 'free'
      ? null
      : (tJson.occupiedSince || activeOrder?.createdAt || null);

    return {
      ...tJson,
      status: effectiveStatus,
      occupiedSince: finalOccupiedSince,
      ...(effectiveStatus === 'free'
        ? {
            currentOrderId: null,
            currentOrderNumber: null,
            currentOrderTotal: 0,
            activeItemCount: 0,
          }
        : {}),
      activeOrder: activeOrder
        ? {
            id: activeOrder._id.toString(),
            orderNumber: activeOrder.orderNumber,
            status: activeOrder.status,
            totalAmount: activeOrder.totalAmount,
            itemCount: activeOrder.items ? activeOrder.items.length : 0,
            items: activeOrder.items || [],
            createdAt: activeOrder.createdAt,
          }
        : null,
      cart: activeCart
        ? {
            itemCount: activeCart.itemCount || (activeCart.items ? activeCart.items.length : 0),
            totalAmount: activeCart.subtotal || 0,
            items: activeCart.items || [],
          }
        : null,
    };
  }

  /**
   * Helper for other services (orderService, cartService) to trigger real-time table update
   */
  async emitTableUpdateForTable(businessId, tableRef) {
    if (!businessId || !tableRef) return;
    try {
      const cleanRef = tableRef.toString().trim();
      const numOnly = parseInt(cleanRef.replace(/\D/g, ''), 10) || 0;
      const isObjectId = mongoose.Types.ObjectId.isValid(cleanRef);

      const tableDoc = await Table.findOne({
        businessId,
        ...(isObjectId
          ? { _id: cleanRef }
          : {
              $or: [
                { name: { $regex: new RegExp(`^${cleanRef}$`, 'i') } },
                { name: `T-${numOnly}` },
                { tableNumber: numOnly },
              ],
            }),
      });

      if (tableDoc) {
        const enriched = await this.enrichTableDoc(businessId, tableDoc);
        socketService.emitTableUpdated(businessId, enriched);
      }
    } catch (err) {
      // non-blocking
    }
  }

  async createTable(businessId, { tableNumber, name, floor, capacity, count = 1, position }) {
    const qty = Math.max(1, parseInt(count, 10) || 1);
    
    // Find current highest tableNumber for this business
    const allTables = await Table.find({ businessId }).sort({ tableNumber: -1 });
    let maxNum = allTables.length > 0 ? (allTables[0].tableNumber || allTables.length) : 0;

    if (qty > 1) {
      const createdList = [];
      for (let i = 1; i <= qty; i++) {
        maxNum++;
        const baseName = name ? name.trim() : 'T';
        const tName = baseName.includes('-') || baseName.includes(' ') ? `${baseName}-${maxNum}` : `${baseName}-${maxNum}`;
        const newT = await Table.create({
          businessId,
          tableNumber: maxNum,
          position: maxNum,
          name: tName,
          floor: floor || 'Ground Floor',
          capacity: capacity || 4,
          status: 'free',
        });
        createdList.push(newT);
      }
      const enrichedList = await Promise.all(createdList.map((t) => this.enrichTableDoc(businessId, t)));
      socketService.emitTableCreated(businessId, enrichedList);
      return createdList;
    }

    // Single Table Creation
    let num = parseInt(tableNumber, 10);
    if (!num || isNaN(num)) {
      num = maxNum + 1;
    } else {
      const existing = await Table.findOne({ businessId, tableNumber: num });
      if (existing) {
        num = maxNum + 1;
      }
    }

    const pos = (position !== undefined && position !== null) ? parseInt(position, 10) : num;

    const table = await Table.create({
      businessId,
      tableNumber: num,
      position: pos,
      name: name || `T-${num}`,
      floor: floor || 'Ground Floor',
      capacity: capacity || 4,
      status: 'free',
    });

    const enriched = await this.enrichTableDoc(businessId, table);
    socketService.emitTableCreated(businessId, enriched);
    return table;
  }

  async updateTable(businessId, tableId, data) {
    const cleanId = (tableId || '').toString().trim();
    const isObjectId = mongoose.Types.ObjectId.isValid(cleanId);
    const numOnly = parseInt(cleanId.replace(/\D/g, ''), 10) || (data.tableNumber ? parseInt(data.tableNumber, 10) : 0);

    const updatePayload = { ...data };
    if (updatePayload.position !== undefined) {
      updatePayload.position = parseInt(updatePayload.position, 10) || 0;
    }

    const query = {
      businessId,
      $or: [
        ...(isObjectId ? [{ _id: cleanId }] : []),
        ...(cleanId.length > 0 ? [{ name: { $regex: new RegExp(`^${cleanId}$`, 'i') } }] : []),
        ...(numOnly > 0 ? [{ name: `T-${numOnly}` }, { tableNumber: numOnly }] : []),
      ],
    };

    let table = await Table.findOneAndUpdate(
      query,
      { $set: updatePayload },
      { new: true, runValidators: true }
    );

    if (!table) {
      // If table wasn't found (e.g. was created offline or with local ID), create it in MongoDB
      const allTables = await Table.find({ businessId }).sort({ tableNumber: -1 });
      const maxNum = allTables.length > 0 ? (allTables[0].tableNumber || allTables.length) : 0;
      const finalNum = data.tableNumber || (numOnly > 0 ? numOnly : maxNum + 1);
      const finalPos = data.position !== undefined ? parseInt(data.position, 10) : finalNum;

      table = await Table.create({
        businessId,
        tableNumber: finalNum,
        position: finalPos,
        name: data.name || (cleanId.length > 0 && !cleanId.startsWith('TBL-') ? cleanId : `T-${finalNum}`),
        floor: data.floor || 'Ground Floor',
        capacity: data.capacity || 4,
        status: data.status || 'free',
      });
    }

    const enriched = await this.enrichTableDoc(businessId, table);
    socketService.emitTableUpdated(businessId, enriched);
    return table;
  }

  async updateTableStatus(businessId, tableId, { status, currentOrderId, occupiedSince }) {
    const cleanId = (tableId || '').toString().trim();
    const isObjectId = mongoose.Types.ObjectId.isValid(cleanId);
    let normalizedStatus = status === 'running_kot' ? 'runningKot' : status;
    const update = { status: normalizedStatus };
    const numOnly = parseInt(cleanId.replace(/\D/g, ''), 10) || 0;

    const query = {
      businessId,
      $or: [
        ...(isObjectId ? [{ _id: cleanId }] : []),
        { name: { $regex: new RegExp(`^${cleanId}$`, 'i') } },
        ...(numOnly > 0 ? [{ name: `T-${numOnly}` }, { tableNumber: numOnly }] : []),
      ],
    };

    if (normalizedStatus === 'occupied' || normalizedStatus === 'runningKot') {
      const existingTable = await Table.findOne(query);
      // Preserve existing occupiedSince if already set; do not restart running timer on KOT or bill print!
      let resolvedOccupiedSince = existingTable?.occupiedSince;
      if (!resolvedOccupiedSince && occupiedSince) {
        const parsed = new Date(occupiedSince);
        if (!isNaN(parsed.getTime())) {
          resolvedOccupiedSince = parsed;
        }
      }
      if (!resolvedOccupiedSince) {
        resolvedOccupiedSince = new Date();
      }
      update.occupiedSince = resolvedOccupiedSince;

      if (currentOrderId && mongoose.Types.ObjectId.isValid(currentOrderId)) {
        update.currentOrderId = currentOrderId;
      }
    } else if (normalizedStatus === 'free') {
      update.occupiedSince = null;
      update.currentOrderId = null;
      update.currentOrderNumber = null;
      update.currentOrderTotal = 0;
      update.activeItemCount = 0;
    }

    const table = await Table.findOneAndUpdate(
      query,
      { $set: update },
      { new: true }
    );

    if (!table) {
      throw ApiError.notFound('Table not found');
    }

    // If table freed, also clean active uncompleted Cart for that table
    if (normalizedStatus === 'free') {
      try {
        const numStr = String(table.tableNumber || '');
        const padded = numStr.padStart(2, '0');
        await Cart.deleteMany({
          businessId,
          orderType: 'dineIn',
          $or: [
            { tableNumber: table.name },
            ...(numStr
              ? [
                  { tableNumber: numStr },
                  { tableNumber: padded },
                  { tableNumber: `T-${numStr}` },
                  { tableNumber: `T${numStr}` },
                  { tableNumber: `T-${padded}` },
                  { tableNumber: `Table ${numStr}` },
                  { tableNumber: { $regex: new RegExp(`^\\s*(?:table|t)?\\s*[-#]?\\s*0*${numStr}\\s*$`, 'i') } },
                ]
              : []),
          ],
        });
      } catch (err) {
        // non-blocking
      }
    }

    const enriched = await this.enrichTableDoc(businessId, table);
    socketService.emitTableUpdated(businessId, enriched);

    return table;
  }

  async deleteTable(businessId, tableId) {
    const table = await Table.findOneAndDelete({ _id: tableId, businessId });
    if (!table) {
      throw ApiError.notFound('Table not found');
    }
    socketService.emitTableDeleted(businessId, tableId);
    return { id: tableId, message: 'Table removed' };
  }

  /**
   * Shift all products, active carts, and running KOT orders from Table A to Table B dynamically
   */
  async shiftTable(businessId, { sourceTable, targetTable }) {
    if (!sourceTable || !targetTable) {
      throw ApiError.badRequest('Source table and target table are required');
    }

    const src = sourceTable.trim();
    const dst = targetTable.trim();
    if (src.toLowerCase() === dst.toLowerCase()) {
      return { message: 'Source and target tables are the same', sourceTable: src, targetTable: dst };
    }

    const srcNum = src.replace(/\D/g, '');
    const dstNum = dst.replace(/\D/g, '');

    const srcMatches = [src, `T-${srcNum}`, srcNum, `T${srcNum}`].filter(Boolean);
    const dstMatches = [dst, `T-${dstNum}`, dstNum, `T${dstNum}`].filter(Boolean);

    const formattedDstName = dst.startsWith('T-') ? dst : (dstNum ? `T-${dstNum}` : dst);

    // 1. Shift Active Orders (pending / preparing)
    const activeOrders = await Order.find({
      businessId,
      status: { $in: ['pending', 'preparing'] },
      orderType: 'dineIn',
      tableNumber: { $in: srcMatches },
    });

    for (const order of activeOrders) {
      order.tableNumber = formattedDstName;
      await order.save();
    }

    // 2. Shift Active Cart
    const sourceCart = await Cart.findOne({
      businessId,
      orderType: 'dineIn',
      tableNumber: { $in: srcMatches },
    });

    let targetCart = await Cart.findOne({
      businessId,
      orderType: 'dineIn',
      tableNumber: { $in: dstMatches },
    });

    if (sourceCart && sourceCart.items && sourceCart.items.length > 0) {
      if (!targetCart) {
        targetCart = new Cart({
          businessId,
          orderType: 'dineIn',
          tableNumber: formattedDstName,
          items: sourceCart.items,
        });
      } else {
        const mergedItems = [...(targetCart.items || [])];
        for (const srcItem of (sourceCart.items || [])) {
          const existingIdx = mergedItems.findIndex(
            (m) => (m.itemId?.toString() === srcItem.itemId?.toString() || m._id?.toString() === srcItem._id?.toString()) && (m.notes || '') === (srcItem.notes || '')
          );
          if (existingIdx !== -1) {
            mergedItems[existingIdx].quantity = (mergedItems[existingIdx].quantity || 1) + (srcItem.quantity || 1);
          } else {
            mergedItems.push(srcItem);
          }
        }
        targetCart.items = mergedItems;
      }
      targetCart.recalculateTotals();
      await targetCart.save();

      // Clear source cart
      sourceCart.items = [];
      sourceCart.recalculateTotals();
      await sourceCart.save();
    }

    // 3. Update Table models status
    const sourceTableDoc = await Table.findOne({
      businessId,
      $or: [{ name: { $in: srcMatches } }, { tableNumber: parseInt(srcNum, 10) || 0 }],
    });

    const targetTableDoc = await Table.findOne({
      businessId,
      $or: [{ name: { $in: dstMatches } }, { tableNumber: parseInt(dstNum, 10) || 0 }],
    });

    let newStatus = 'free';
    if (activeOrders.length > 0) {
      newStatus = 'runningKot';
    } else if (targetCart && targetCart.items && targetCart.items.length > 0) {
      newStatus = 'occupied';
    }

    const sourceOccupiedSince = sourceTableDoc?.occupiedSince;
    if (sourceTableDoc) {
      sourceTableDoc.status = 'free';
      sourceTableDoc.occupiedSince = null;
      sourceTableDoc.currentOrderId = null;
      sourceTableDoc.currentOrderNumber = null;
      sourceTableDoc.currentOrderTotal = 0;
      sourceTableDoc.activeItemCount = 0;
      await sourceTableDoc.save();
    }

    if (targetTableDoc) {
      targetTableDoc.status = newStatus;
      if (newStatus !== 'free') {
        targetTableDoc.occupiedSince = targetTableDoc.occupiedSince || sourceOccupiedSince || new Date();
        if (activeOrders.length > 0) {
          targetTableDoc.currentOrderId = activeOrders[0]._id;
          targetTableDoc.currentOrderNumber = activeOrders[0].orderNumber;
          targetTableDoc.currentOrderTotal = activeOrders.reduce((sum, o) => sum + (o.totalAmount || 0), 0);
          targetTableDoc.activeItemCount = activeOrders.reduce((sum, o) => sum + (o.items ? o.items.length : 0), 0);
        } else if (targetCart && targetCart.items) {
          targetTableDoc.currentOrderTotal = targetCart.subtotal || 0;
          targetTableDoc.activeItemCount = targetCart.items.length;
        }
      }
      await targetTableDoc.save();
    }

    // Broadcast both source and target table updates in real-time
    const enrichedSource = sourceTableDoc ? await this.enrichTableDoc(businessId, sourceTableDoc) : null;
    const enrichedTarget = targetTableDoc ? await this.enrichTableDoc(businessId, targetTableDoc) : null;
    const batch = [enrichedSource, enrichedTarget].filter(Boolean);
    if (batch.length > 0) {
      socketService.emitTablesBatchUpdated(businessId, batch);
    }

    return {
      shiftedOrdersCount: activeOrders.length,
      shiftedCartItemsCount: targetCart?.items?.length || 0,
      sourceTable: src,
      targetTable: formattedDstName,
      targetTableStatus: newStatus,
    };
  }

  /**
   * Generate table QR ordering URLs and metadata for all restaurant tables
   * Format: apnaposs.vercel.app/:slug/R=:restaurantCode&T=T01
   */
  async getTableQrs(businessId) {
    const business = await Business.findById(businessId).lean();
    if (!business) {
      throw new ApiError(404, 'Business not found');
    }

    const rawSlug = business.profile?.slug || business.slug || '';
    const companyName = business.profile?.companyName || business.profile?.name || 'Restaurant';
    const slug = rawSlug || companyName.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '') || 'store';
    const restaurantCode = business.restaurantCode || 'R1';

    let tables = await this.getTables(businessId);

    const baseUrl = `https://apnaposs.vercel.app/${slug}`;
    const tableQrs = tables.map((t) => {
      const num = t.tableNumber || 1;
      const tCode = `T${String(num).padStart(2, '0')}`;
      const directUrl = `${baseUrl}/R=${restaurantCode}&T=${tCode}`;
      const queryUrl = `${baseUrl}?R=${restaurantCode}&T=${tCode}`;
      return {
        id: (t._id || t.id).toString(),
        tableNumber: num,
        name: t.name || `Table ${num}`,
        tableCode: tCode,
        floor: t.floor || 'Ground Floor',
        capacity: t.capacity || 4,
        status: t.status || 'free',
        directUrl,
        queryUrl,
        displayUrl: `apnaposs.vercel.app/${slug}/R=${restaurantCode}&T=${tCode}`,
      };
    });

    return {
      businessId: business._id.toString(),
      companyName,
      slug,
      restaurantCode,
      baseUrl,
      count: tableQrs.length,
      tables: tableQrs,
    };
  }
}

module.exports = new TableService();
