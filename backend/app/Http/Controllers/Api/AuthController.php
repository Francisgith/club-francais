<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;

class AuthController extends Controller
{
    /**
     * Connexion
     */
    public function login(Request $request): JsonResponse
    {
        $fields = $request->validate([
            'email' => 'required|email',
            'password' => 'required|string',
        ]);

        $user = User::with('member')->where('email', $fields['email'])->first();

        if (!$user || !Hash::check($fields['password'], $user->password)) {
            return response()->json([
                'status' => 'error',
                'message' => 'Identifiants invalides (email ou mot de passe incorrect).',
            ], 401);
        }

        // Si l'utilisateur est admin, accès direct
        if ($user->role === 'admin') {
            $token = $user->createToken('club_admin_token')->plainTextToken;
            return response()->json([
                'status' => 'success',
                'message' => 'Connexion administrateur réussie',
                'token' => $token,
                'user' => [
                    'id' => $user->id,
                    'name' => $user->name,
                    'email' => $user->email,
                    'role' => 'admin',
                    'status' => 'active',
                ],
            ]);
        }

        // Pour un membre, vérifier son statut dans le cycle de validation
        if ($user->status === 'pending_verification') {
            return response()->json([
                'status' => 'pending_verification',
                'message' => 'Veuillez saisir votre code de vérification reçu par email.',
                'email' => $user->email,
                'dev_code' => $user->verification_code,
            ], 200);
        }

        if ($user->status === 'pending_approval') {
            return response()->json([
                'status' => 'pending_approval',
                'message' => 'Votre email a été vérifié. Votre demande d\'adhésion est en attente d\'approbation par l\'administrateur du club.',
                'email' => $user->email,
                'user' => [
                    'id' => $user->id,
                    'name' => $user->name,
                    'email' => $user->email,
                    'role' => 'member',
                    'status' => 'pending_approval',
                ],
            ], 200);
        }

        if ($user->status === 'rejected') {
            return response()->json([
                'status' => 'rejected',
                'message' => 'Votre demande d\'adhésion au Club Français a été refusée par l\'administration.',
            ], 403);
        }

        // Statut actif -> Connexion membre autorisée
        $token = $user->createToken('club_member_token')->plainTextToken;

        return response()->json([
            'status' => 'success',
            'message' => 'Connexion réussie',
            'token' => $token,
            'user' => [
                'id' => $user->id,
                'name' => $user->name,
                'email' => $user->email,
                'phone' => $user->phone,
                'role' => 'member',
                'status' => 'active',
                'member_id' => $user->member_id,
                'member' => $user->member,
            ],
        ]);
    }

    /**
     * Inscription d'un nouveau membre (création de compte personnel)
     */
    public function register(Request $request): JsonResponse
    {
        $fields = $request->validate([
            'first_name' => 'required|string|max:100',
            'last_name' => 'required|string|max:100',
            'email' => 'required|email|unique:users,email',
            'phone' => 'required|string|max:30',
            'password' => 'required|string|min:6',
        ]);

        // Code de vérification OTP à 6 chiffres
        $code = (string) random_int(100000, 999999);

        $fullName = trim("{$fields['first_name']} {$fields['last_name']}");

        $user = User::create([
            'name' => $fullName,
            'email' => $fields['email'],
            'phone' => $fields['phone'],
            'password' => Hash::make($fields['password']),
            'role' => 'member',
            'status' => 'pending_verification',
            'verification_code' => $code,
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'Compte créé avec succès. Veuillez saisir votre code de vérification.',
            'email' => $user->email,
            'dev_code' => $code, // Transmis pour faciliter les tests sans SMTP externe
        ], 201);
    }

    /**
     * Vérification du code OTP email
     */
    public function verifyCode(Request $request): JsonResponse
    {
        $fields = $request->validate([
            'email' => 'required|email',
            'code' => 'required|string|size:6',
        ]);

        $user = User::where('email', $fields['email'])->first();

        if (!$user) {
            return response()->json([
                'status' => 'error',
                'message' => 'Utilisateur introuvable.',
            ], 404);
        }

        if ($user->verification_code !== $fields['code']) {
            return response()->json([
                'status' => 'error',
                'message' => 'Code de vérification incorrect. Veuillez réessayer.',
            ], 422);
        }

        // Email vérifié -> Statut passe à pending_approval pour l'administrateur
        $user->email_verified_at = now();
        $user->status = 'pending_approval';
        $user->verification_code = null;
        $user->save();

        return response()->json([
            'status' => 'success',
            'message' => 'Votre email a été vérifié avec succès ! Votre demande est maintenant en attente de validation par l\'administrateur du club.',
            'user' => [
                'id' => $user->id,
                'name' => $user->name,
                'email' => $user->email,
                'status' => 'pending_approval',
            ],
        ]);
    }

    /**
     * Renvoi d'un nouveau code OTP
     */
    public function resendCode(Request $request): JsonResponse
    {
        $fields = $request->validate([
            'email' => 'required|email',
        ]);

        $user = User::where('email', $fields['email'])->first();

        if (!$user) {
            return response()->json(['status' => 'error', 'message' => 'Utilisateur introuvable.'], 404);
        }

        $newCode = (string) random_int(100000, 999999);
        $user->verification_code = $newCode;
        $user->save();

        return response()->json([
            'status' => 'success',
            'message' => 'Un nouveau code de vérification a été généré.',
            'dev_code' => $newCode,
        ]);
    }

    /**
     * Vérifier l'état de validation d'un compte (pour l'écran d'attente)
     */
    public function checkStatus(Request $request): JsonResponse
    {
        $email = $request->query('email');
        if (!$email) {
            return response()->json(['status' => 'error', 'message' => 'Email manquant.'], 422);
        }

        $user = User::with('member')->where('email', $email)->first();
        if (!$user) {
            return response()->json(['status' => 'error', 'message' => 'Utilisateur introuvable.'], 404);
        }

        $token = null;
        if ($user->status === 'active') {
            $token = $user->createToken('club_member_token')->plainTextToken;
        }

        return response()->json([
            'status' => 'success',
            'user_status' => $user->status,
            'role' => $user->role,
            'token' => $token,
            'user' => $user,
        ]);
    }

    /**
     * Profil de l'utilisateur connecté
     */
    public function me(Request $request): JsonResponse
    {
        $user = $request->user()->load('member.payments');

        return response()->json([
            'status' => 'success',
            'user' => $user,
        ]);
    }

    /**
     * Déconnexion
     */
    public function logout(Request $request): JsonResponse
    {
        if ($request->user() && $request->user()->currentAccessToken()) {
            $request->user()->currentAccessToken()->delete();
        }

        return response()->json([
            'status' => 'success',
            'message' => 'Session terminée avec succès',
        ]);
    }

    /**
     * Mise à jour du profil utilisateur / administrateur
     */
    public function updateProfile(Request $request): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            $userId = $request->input('user_id');
            if ($userId) {
                $user = User::find($userId);
            }
        }

        if (!$user) {
            return response()->json(['status' => 'error', 'message' => 'Utilisateur introuvable.'], 404);
        }

        $validated = $request->validate([
            'name' => 'sometimes|required|string|max:255',
            'phone' => 'nullable|string|max:50',
            'password' => 'nullable|string|min:6',
        ]);

        if (!empty($validated['name'])) {
            $user->name = $validated['name'];
        }
        if (isset($validated['phone'])) {
            $user->phone = $validated['phone'];
        }
        if (!empty($validated['password'])) {
            $user->password = Hash::make($validated['password']);
        }
        $user->save();

        // Mettre à jour la fiche membre liée si existante
        if ($user->member_id) {
            $member = \App\Models\Member::find($user->member_id);
            if ($member) {
                $parts = explode(' ', $user->name, 2);
                $member->first_name = $parts[0] ?? $user->name;
                $member->last_name = $parts[1] ?? '';
                if ($user->phone) {
                    $member->phone = $user->phone;
                }
                $member->save();
            }
        }

        return response()->json([
            'status' => 'success',
            'message' => 'Votre profil a été mis à jour avec succès.',
            'user' => $user->load('member'),
        ]);
    }
}
