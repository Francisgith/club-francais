<?php

use App\Http\Controllers\Api\ActivityController;
use App\Http\Controllers\Api\ApprovalController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\DashboardController;
use App\Http\Controllers\Api\MemberController;
use App\Http\Controllers\Api\MemberPortalController;
use App\Http\Controllers\Api\PaymentController;
use App\Http\Controllers\Api\VideoLessonController;
use Illuminate\Support\Facades\Route;

// =========================================================================
// 1. AUTHENTIFICATION & CYCLE DE VALIDATION (Ouvert à tous)
// =========================================================================
Route::post('/auth/login', [AuthController::class, 'login']);
Route::post('/auth/register', [AuthController::class, 'register']);
Route::post('/auth/verify-code', [AuthController::class, 'verifyCode']);
Route::post('/auth/resend-code', [AuthController::class, 'resendCode']);
Route::get('/auth/check-status', [AuthController::class, 'checkStatus']);
Route::put('/auth/profile', [AuthController::class, 'updateProfile']);

Route::middleware('auth:sanctum')->group(function () {
    Route::get('/auth/me', [AuthController::class, 'me']);
    Route::post('/auth/logout', [AuthController::class, 'logout']);
});

// =========================================================================
// 2. ESPACE CLIENT / MEMBRE (Réservé au membre pour ses données personnelles)
// =========================================================================
Route::get('/member/dashboard', [MemberPortalController::class, 'dashboard']);
Route::get('/member/payments', [MemberPortalController::class, 'myPayments']);
Route::post('/member/pay-fee', [MemberPortalController::class, 'payMyFee']);
// Protégées (utilisateur connecté)
Route::post('/payments/mobile-money/initiate', [PaymentController::class, 'initiate']);
Route::get('/payments/{id}/status', [PaymentController::class, 'paymentStatus']);

// Publique (appelée par l'opérateur, protégée par le token dans l'URL)
Route::post('/payments/callback/{operator}/{token}', [PaymentController::class, 'callback']);
// Activités & Leçons vidéo pour les membres
Route::get('/activities', [ActivityController::class, 'index']);
Route::get('/activities/{id}', [ActivityController::class, 'show']);
Route::post('/activities', [ActivityController::class, 'store']);

Route::get('/video-lessons', [VideoLessonController::class, 'index']);
Route::get('/video-lessons/{id}', [VideoLessonController::class, 'show']);
Route::post('/video-lessons', [VideoLessonController::class, 'store']);
Route::put('/video-lessons/{id}', [VideoLessonController::class, 'update']);
Route::delete('/video-lessons/{id}', [VideoLessonController::class, 'destroy']);

// =========================================================================
// 3. ESPACE ADMINISTRATEUR (Validation, Dashboard Financier & Recouvrement)
// =========================================================================
// Approbation des demandes d'adhésion par l'admin
Route::get('/admin/pending-members', [ApprovalController::class, 'pendingMembers']);
Route::post('/admin/approve-member/{id}', [ApprovalController::class, 'approve']);
Route::post('/admin/reject-member/{id}', [ApprovalController::class, 'reject']);

// Tableau de bord financier global
Route::get('/dashboard/summary', [DashboardController::class, 'summary']);

// Gestion globale des membres et encaissement
Route::apiResource('members', MemberController::class);
Route::apiResource('payments', PaymentController::class);
