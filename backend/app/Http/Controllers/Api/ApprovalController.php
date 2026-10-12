<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Member;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class ApprovalController extends Controller
{
    /**
     * Liste des demandes d'adhésion en attente de validation par l'admin
     */
    public function pendingMembers(): JsonResponse
    {
        $pendingUsers = User::where('role', 'member')
            ->where('status', 'pending_approval')
            ->orderBy('created_at', 'desc')
            ->get();

        return response()->json([
            'status' => 'success',
            'count' => $pendingUsers->count(),
            'data' => $pendingUsers,
        ]);
    }

    /**
     * Valider une adhésion (l'admin confirme et crée la fiche membre)
     */
    public function approve(Request $request, int $id): JsonResponse
    {
        $user = User::findOrFail($id);

        $validated = $request->validate([
            'category' => 'nullable|string|max:50',
            'monthly_fee' => 'nullable|numeric|min:0',
        ]);

        $category = $validated['category'] ?? 'Membre standard';
        $monthlyFee = $validated['monthly_fee'] ?? 10000;

        // Découpage du nom
        $parts = explode(' ', $user->name, 2);
        $firstName = $parts[0] ?? $user->name;
        $lastName = $parts[1] ?? '';

        // Créer ou récupérer la fiche membre
        $member = Member::create([
            'first_name' => $firstName,
            'last_name' => $lastName,
            'email' => $user->email,
            'phone' => $user->phone ?? '',
            'category' => $category,
            'monthly_fee' => $monthlyFee,
            'joined_date' => now()->toDateString(),
            'status' => 'actif',
        ]);

        // Activer le compte utilisateur et le lier au membre
        $user->status = 'active';
        $user->member_id = $member->id;
        $user->save();

        return response()->json([
            'status' => 'success',
            'message' => "L'adhésion de {$user->name} a été validée avec succès !",
            'user' => $user->load('member'),
        ]);
    }

    /**
     * Refuser une demande d'adhésion
     */
    public function reject(Request $request, int $id): JsonResponse
    {
        $user = User::findOrFail($id);
        $user->status = 'rejected';
        $user->save();

        return response()->json([
            'status' => 'success',
            'message' => "La demande d'adhésion de {$user->name} a été refusée.",
            'user' => $user,
        ]);
    }
}
