const Joi = require('joi');

const registerSchema = Joi.object({
  email: Joi.string()
    .email()
    .required()
    .trim()
    .lowercase()
    .messages({
      'string.empty': 'Email is required',
      'string.email': 'Please provide a valid email address',
      'any.required': 'Email is required',
    }),
  password: Joi.string()
    .min(6)
    .max(128)
    .required()
    .messages({
      'string.empty': 'Password is required',
      'string.min': 'Password must be at least 6 characters long',
      'any.required': 'Password is required',
    }),
  phone: Joi.string().allow('', null).optional(),
});

const loginSchema = Joi.object({
  email: Joi.string()
    .required()
    .trim()
    .messages({
      'string.empty': 'Email or phone number is required',
      'any.required': 'Email or phone number is required',
    }),
  password: Joi.string().required().messages({
    'string.empty': 'Password is required',
    'any.required': 'Password is required',
  }),
});

const refreshSchema = Joi.object({
  refreshToken: Joi.string().required().messages({
    'string.empty': 'Refresh token is required',
    'any.required': 'Refresh token is required',
  }),
});

const resetPasswordSchema = Joi.object({
  email: Joi.string()
    .email()
    .required()
    .trim()
    .lowercase()
    .messages({
      'string.empty': 'Email is required',
      'string.email': 'Please provide a valid email address',
      'any.required': 'Email is required',
    }),
  newPassword: Joi.string()
    .min(6)
    .max(128)
    .required()
    .messages({
      'string.empty': 'New password is required',
      'string.min': 'New password must be at least 6 characters long',
      'any.required': 'New password is required',
    }),
});

const staffLoginSchema = Joi.object({
  identifier: Joi.string().allow('', null).optional(),
  employeeId: Joi.string().allow('', null).optional(),
  email: Joi.string().allow('', null).optional(),
  phone: Joi.string().allow('', null).optional(),
  password: Joi.string().allow('', null).optional(),
  pin: Joi.string().allow('', null).optional(),
});

const checkUserSchema = Joi.object({
  email: Joi.string().allow('', null).optional(),
  phone: Joi.string().allow('', null).optional(),
});

const sendEmailOtpSchema = Joi.object({
  email: Joi.string()
    .email()
    .required()
    .trim()
    .lowercase()
    .messages({
      'string.empty': 'Email is required',
      'string.email': 'Please provide a valid email address',
      'any.required': 'Email is required',
    }),
  purpose: Joi.string().trim().max(40).allow('', null).optional(),
});

const verifyEmailOtpSchema = Joi.object({
  email: Joi.string()
    .email()
    .required()
    .trim()
    .lowercase()
    .messages({
      'string.empty': 'Email is required',
      'string.email': 'Please provide a valid email address',
      'any.required': 'Email is required',
    }),
  otp: Joi.string()
    .trim()
    .required()
    .messages({
      'string.empty': 'OTP code is required',
      'any.required': 'OTP code is required',
    }),
  purpose: Joi.string().trim().max(40).allow('', null).optional(),
});

module.exports = {
  registerSchema,
  loginSchema,
  staffLoginSchema,
  refreshSchema,
  resetPasswordSchema,
  checkUserSchema,
  sendEmailOtpSchema,
  verifyEmailOtpSchema,
};

