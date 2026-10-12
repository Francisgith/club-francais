<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Resend, Postmark, AWS, and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

    'mobile_money' => [
    'callback_token' => env('MM_CALLBACK_TOKEN'),
    'mvola' => [
        'base_url' => env('MVOLA_BASE_URL'),          // sandbox ou production, fourni par MVola
        'consumer_key' => env('MVOLA_CONSUMER_KEY'),
        'consumer_secret' => env('MVOLA_CONSUMER_SECRET'),
        'partner_name' => env('MVOLA_PARTNER_NAME', 'Club Francais'),
        'merchant_msisdn' => env('MVOLA_MERCHANT_MSISDN'), // numéro du club qui reçoit l'argent
    ],
],

];

