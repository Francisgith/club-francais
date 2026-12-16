<?php

use Illuminate\Support\Facades\Route;

// Ce backend n'est plus utilisé par l'application mobile : l'authentification
// et les paiements Mobile Money sont désormais gérés par Supabase
// (Edge Functions « payments-initiate », « payments-status », « payments-callback »).
//
// La seule route conservée sert de vérification de disponibilité.

Route::get('/health', fn () => response()->json(['status' => 'ok']));
