const mongoose = require('mongoose');

const pointSchema = new mongoose.Schema(
  {
    type: {
      type: String,
      enum: ['Point'],
      default: 'Point',
    },
    coordinates: {
      type: [Number], // [longitude, latitude]
      default: [0, 0],
    },
  },
  { _id: false }
);

const businessSchema = new mongoose.Schema(
  {
    ownerId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
      unique: true,
      index: true,
    },
    profile: {
      slug: { type: String, default: '', trim: true, lowercase: true },
      tagline: { type: String, default: '', trim: true },
      profileImage: { type: String, default: '' },
      name: { type: String, default: '', trim: true },
      phone: { type: String, default: '', trim: true },
      companyName: { type: String, default: '', trim: true },
      website: { type: String, default: '', trim: true },
      referralCode: { type: String, default: '', trim: true },
    },
    profileHistory: [
      {
        updatedAt: { type: Date, default: Date.now },
        updatedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
        previousProfile: {
          name: { type: String, default: '' },
          companyName: { type: String, default: '' },
          profileLogo: { type: String, default: '' },
          phone: { type: String, default: '' },
        },
        updatedProfile: {
          name: { type: String, default: '' },
          companyName: { type: String, default: '' },
          profileLogo: { type: String, default: '' },
          phone: { type: String, default: '' },
        },
        changedFields: [{ type: String }],
        changeReason: { type: String, default: 'Profile update from Business Settings Hub' },
        ipAddress: { type: String, default: '' },
      },
    ],
    business: {
      country: { type: String, default: 'IN', trim: true },
      currency: { type: String, default: 'INR', trim: true },
      timezone: { type: String, default: 'Asia/Kolkata', trim: true },
      businessType: { type: String, default: 'Restaurant', trim: true },
    },
    address: {
      addressLine: { type: String, default: '', trim: true },
      building: { type: String, default: '', trim: true },
      landmark: { type: String, default: '', trim: true },
      placeType: {
        type: String,
        enum: ['home', 'work', 'other'],
        default: 'work',
      },
      city: { type: String, default: '', trim: true },
      state: { type: String, default: '', trim: true },
      country: { type: String, default: 'IN', trim: true },
      postalCode: { type: String, default: '', trim: true },
      location: {
        type: pointSchema,
        default: () => ({ type: 'Point', coordinates: [0, 0] }),
      },
    },
    orderSettings: {
      openingTime: { type: String, default: '' },
      closingTime: { type: String, default: '' },
      services: {
        dineIn: { type: Boolean, default: true },
        takeaway: { type: Boolean, default: false },
        delivery: { type: Boolean, default: false },
      },
      tax: {
        type: {
          type: String,
          enum: ['gst', 'no_gst'],
          default: 'gst',
        },
        gstNumber: { type: String, default: '', trim: true },
        percentage: { type: Number, default: 5 },
      },
      restaurantType: {
        type: String,
        enum: ['pure_veg', 'non_veg', 'both'],
        default: 'both',
      },
      paymentMethods: {
        cash: { type: Boolean, default: true },
        upi: { type: Boolean, default: true },
        card: { type: Boolean, default: false },
      },
      upiId: { type: String, default: '', trim: true },
      paymentSettings: {
        configured: { type: Boolean, default: false },
        activeScope: {
          type: String,
          enum: ['profile', 'table_qr'],
          default: 'profile',
        },
        upiOptions: {
          type: [String],
          default: [],
        },
        channels: {
          profile: {
            payAtStore: {
              enabled: { type: Boolean, default: true },
            },
            onlinePayment: {
              enabled: { type: Boolean, default: true },
              gatewayType: {
                type: String,
                enum: ['upi', 'razorpay', 'gateway'],
                default: 'upi',
              },
              upiId: { type: String, default: '', trim: true },
              acceptedMethods: {
                upi: { type: Boolean, default: true },
                cards: { type: Boolean, default: true },
                netBanking: { type: Boolean, default: true },
                wallets: { type: Boolean, default: true },
              },
            },
            cod: {
              enabled: { type: Boolean, default: true },
              limit: { type: Number, default: 2000, min: 0 },
              applyCharges: { type: Boolean, default: false },
              chargeAmount: { type: Number, default: 0, min: 0 },
              paymentMode: {
                type: String,
                enum: ['full', 'partial'],
                default: 'full',
              },
              minOnlinePaymentType: {
                type: String,
                enum: ['percent', 'fixed'],
                default: 'percent',
              },
              minOnlinePaymentValue: { type: Number, default: 20, min: 0 },
            },
            defaultMethod: {
              type: String,
              enum: ['pay_at_store', 'online_payment', 'cod'],
              default: 'online_payment',
            },
            showOptionsMode: {
              type: String,
              enum: ['all_enabled', 'dropdown', 'selected_only'],
              default: 'all_enabled',
            },
          },
          table_qr: {
            payAtStore: {
              enabled: { type: Boolean, default: true },
            },
            onlinePayment: {
              enabled: { type: Boolean, default: false },
              gatewayType: {
                type: String,
                enum: ['upi', 'razorpay', 'gateway'],
                default: 'upi',
              },
              upiId: { type: String, default: '', trim: true },
              acceptedMethods: {
                upi: { type: Boolean, default: true },
                cards: { type: Boolean, default: true },
                netBanking: { type: Boolean, default: false },
                wallets: { type: Boolean, default: true },
              },
            },
            cod: {
              enabled: { type: Boolean, default: false },
              limit: { type: Number, default: 0, min: 0 },
              applyCharges: { type: Boolean, default: false },
              chargeAmount: { type: Number, default: 0, min: 0 },
              paymentMode: {
                type: String,
                enum: ['full', 'partial'],
                default: 'full',
              },
              minOnlinePaymentType: {
                type: String,
                enum: ['percent', 'fixed'],
                default: 'percent',
              },
              minOnlinePaymentValue: { type: Number, default: 20, min: 0 },
            },
            defaultMethod: {
              type: String,
              enum: ['pay_at_store', 'online_payment', 'cod'],
              default: 'pay_at_store',
            },
            showOptionsMode: {
              type: String,
              enum: ['all_enabled', 'dropdown', 'selected_only'],
              default: 'all_enabled',
            },
          },
        },
      },
      tableCount: { type: Number, default: 0, min: 0 },
      posViewMode: {
        type: String,
        enum: ['with_image', 'without_image'],
        default: 'with_image',
      },
      enableChotuVoice: {
        type: Boolean,
        default: true,
      },
      deliverySettings: {
        enabled: { type: Boolean },
        configured: { type: Boolean, default: false },
        chargeMode: {
          type: String,
          enum: ['standard', 'free_all'],
          default: 'standard',
        },
        baseCharge: { type: Number, default: 0 },
        baseDistanceKm: { type: Number, default: 5 },
        chargePerKm: { type: Number, default: 0 },
        freeDeliveryEnabled: { type: Boolean, default: false },
        freeDeliveryMinOrder: { type: Number, default: 0 },
        maxDistanceKm: { type: Number, default: 10 },
        preparationTimeMinutes: { type: Number, default: 20 },
        estimatedDeliveryTime: { type: String, default: '30 – 45 mins' },
        availabilityMode: {
          type: String,
          enum: ['all_days', 'custom'],
          default: 'all_days',
        },
        availableDays: {
          type: [String],
          default: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
        },
        startTime: { type: String, default: '09:00 AM' },
        endTime: { type: String, default: '11:00 PM' },
      },
    },
    storefront: {
      isOnline: { type: Boolean, default: true },
      themeColorHex: { type: Number, default: 0xFFE65100 },
      themeColorEndHex: { type: Number, default: null },
      deliveryEta: { type: String, default: '' },
      pickupEta: { type: String, default: '' },
      banners: [{
        id: String, tag: String, headline: String, subtitle: String,
        ctaText: String, imageUrl: String, accentColorHex: Number,
        gradientStartHex: Number, gradientEndHex: Number,
        templateId: String, category: String,
        redirectType: String, redirectTarget: String,
        couponCode: String, discountText: String,
        isActive: { type: Boolean, default: true },
        showInOnlineStore: { type: Boolean, default: true },
        showInTableQr: { type: Boolean, default: true },
        displayOrder: { type: Number, default: 0 },
        startDate: Date,
        endDate: Date,
      }],
    },
    whatsappSettings: {
      enabled: { type: Boolean, default: false },
      phoneNumberId: { type: String, default: '', trim: true },
      phoneNumber: { type: String, default: '', trim: true },
      wabaId: { type: String, default: '', trim: true },
      accessToken: { type: String, default: '', trim: true },
      appSecret: { type: String, default: '', trim: true },
      webhookVerifyToken: { type: String, default: '', trim: true },
      connectedAt: { type: Date, default: null },
    },
    metaPartnerSettings: {
      isPartnerManaged: { type: Boolean, default: false },
      partnerAdminEmail: { type: String, default: 'sooftcode@gmail.com', trim: true },
      businessPortfolioId: { type: String, default: '', trim: true },
      coManagementStatus: { type: String, default: 'none' }, // 'none', 'pending', 'active'
      onboardingType: { type: String, default: 'embedded_signup' }, // 'embedded_signup', 'co_management', 'direct'
      qualityRating: { type: String, default: 'GREEN' }, // 'GREEN', 'YELLOW', 'RED', 'UNKNOWN'
      messagingTier: { type: String, default: 'TIER_1K' }, // 'TIER_1K', 'TIER_10K', 'TIER_100K', 'TIER_UNLIMITED'
      displayNameStatus: { type: String, default: 'APPROVED' }, // 'APPROVED', 'PENDING', 'REJECTED'
      verifiedName: { type: String, default: '', trim: true },
      aboutBio: { type: String, default: '', trim: true },
      address: { type: String, default: '', trim: true },
      email: { type: String, default: '', trim: true },
      website: { type: String, default: '', trim: true },
      connectedAt: { type: Date, default: null },
      channels: [{
        channelId: { type: String, default: () => new mongoose.Types.ObjectId().toString() },
        name: { type: String, default: 'Primary WhatsApp', trim: true },
        phoneNumber: { type: String, default: '', trim: true },
        phoneNumberId: { type: String, default: '', trim: true },
        wabaId: { type: String, default: '', trim: true },
        isActive: { type: Boolean, default: true },
        status: { type: String, default: 'ACTIVE' },
        integrationStatus: { type: String, default: 'Active Meta Cloud API' },
        pinRegistered: { type: Boolean, default: false },
        webhookSubscribed: { type: Boolean, default: true },
        createdAt: { type: Date, default: Date.now },
      }],
    },
    aiChatAgentSettings: {
      enabled: { type: Boolean, default: false },
      persona: { type: String, default: 'friendly' }, // 'friendly', 'professional', 'chef', 'sales', 'hinglish'
      agentName: { type: String, default: 'Apna AI Assistant', trim: true },
      greeting: {
        type: String,
        default: "Namaste {customer_name}! Welcome to {restaurant_name}. How can I assist you today? You can ask for our menu recommendations, today's special offers, or table bookings!",
      },
      autoMenuSuggest: { type: Boolean, default: true },
      autoOrderTaking: { type: Boolean, default: true },
      systemPrompt: {
        type: String,
        default: 'You are an intelligent, courteous AI hospitality assistant for {restaurant_name}. Help customers explore the menu, check prices, recommend chef specialties, take orders accurately, and answer common questions promptly.',
      },
      customInstructions: { type: String, default: '' },
      customAutoReplyEnabled: { type: Boolean, default: false },
      customAutoReplyMessage: {
        type: String,
        default: 'Hello {customer_name}! Thank you for messaging {restaurant_name}. How can we assist you today? To view our menu or place an order, simply reply with "Menu" or "Hi". For inquiries or table bookings, call us at {phone}.',
      },
      customAutoReplySteps: [
        {
          id: { type: String },
          stepName: { type: String, default: '' },
          triggerKeyword: { type: String, default: '' },
          responseMessage: { type: String, default: '' },
          actionType: { type: String, default: 'reply' },
          order: { type: Number, default: 0 },
        },
      ],
      apiKey: { type: String, default: '', trim: true },
      model: { type: String, default: 'gemini-2.0-flash' },
      businessHoursOnly: { type: Boolean, default: false },
      autoReplyDelaySeconds: { type: Number, default: 2 },
    },
    subscriptionRenewalOrderIds: { type: [String], default: [], select: false },
    isSubscription: { type: Boolean, default: false, set(value) {
      if (typeof value !== 'boolean') throw new mongoose.Error.CastError('Boolean', value, 'isSubscription');
      return value;
    } },
    subscriptionExpiresAt: { type: Date, default: null, index: true, set(value) {
      if (value === null) return value;
      if (!(value instanceof Date) && !(typeof value === 'string' && /^\d{4}-\d{2}-\d{2}T.*(?:Z|[+-]\d{2}:\d{2})$/.test(value))) {
        throw new mongoose.Error.CastError('Date', value, 'subscriptionExpiresAt');
      }
      const date = new Date(value);
      if (!Number.isFinite(date.getTime())) throw new mongoose.Error.CastError('Date', value, 'subscriptionExpiresAt');
      return date;
    } },
    isChotuAiActive: { type: Boolean, default: false, set(value) {
      if (typeof value !== 'boolean') throw new mongoose.Error.CastError('Boolean', value, 'isChotuAiActive');
      return value;
    } },
    subscription: {
      isActive: { type: Boolean, default: false }, // false for new user until unlocked/paid!
      status: {
        type: String,
        enum: ['active', 'inactive', 'expired', 'trial', 'cancelled'],
        default: 'inactive',
      },
      plan: {
        type: String,
        default: 'standard',
      },
      amount: { type: Number, default: 300 },
      upiId: { type: String, default: '9709593705@ybl' },
      activatedAt: { type: Date, default: null },
      expiresAt: { type: Date, default: null },
      paymentRef: { type: String, default: '' },
    },
  },
  {
    timestamps: true,
    toJSON: {
      transform(doc, ret) {
        ret.id = ret._id;
        delete ret._id;
        delete ret.__v;
        return ret;
      },
    },
  }
);

businessSchema.index({ 'address.location': '2dsphere' });
businessSchema.index({ 'profile.slug': 1 });
businessSchema.index({ slug: 1 });
businessSchema.index({ 'storefront.slug': 1 });

const Business = mongoose.model('Business', businessSchema);

module.exports = Business;
