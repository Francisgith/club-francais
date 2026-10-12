<?php

namespace App\Services;

use App\Models\Payment;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

class MobileMoneyGateway
{
    public static function normalizePhone(string $phone): string
    {
        $digits = preg_replace('/\D/', '', $phone);
        if (str_starts_with($digits, '261')) {
            $digits = '0' . substr($digits, 3);
        }
        return $digits;
    }

    /**
     * Lance la demande de débit chez l'opérateur.
     * Retourne ['status' => 'en_attente', 'reference' => string, 'redirect_url' => ?string]
     */
    public function charge(Payment $payment, string $operator, string $phone): array
    {
        return match ($operator) {
            'yas', 'mvola' => $this->chargeMvola($payment, self::normalizePhone($phone)),
            // 'orange_money' => $this->chargeOrange(...),   // à ajouter après l'accord marchand
            // 'airtel_money' => $this->chargeAirtel(...),   // ou via un agrégateur
            default => throw new \RuntimeException("Opérateur $operator non encore activé."),
        };
    }

    /**
     * Interroge l'opérateur sur l'état réel d'une transaction.
     * Retourne 'valide' | 'annule' | 'en_attente'
     */
    public function checkStatus(Payment $payment, string $operator): string
    {
        return match ($operator) {
            'yas', 'mvola' => $this->statusMvola($payment),
            default => 'en_attente',
        };
    }

    // ---------------- MVola (à confirmer avec la doc officielle) ----------------

    private function mvolaConfig(): array
    {
        return config('services.mobile_money.mvola');
    }

    private function mvolaToken(): string
    {
        $c = $this->mvolaConfig();

        return Cache::remember('mvola_token', 3000, function () use ($c) {
            $res = Http::asForm()
                ->withBasicAuth($c['consumer_key'], $c['consumer_secret'])
                ->withHeaders(['Cache-Control' => 'no-cache'])
                ->post($c['base_url'] . '/token', [
                    'grant_type' => 'client_credentials',
                    'scope' => 'EXT_INT_MVOLA_SCOPE',
                ]);

            if ($res->failed()) {
                throw new \RuntimeException('Authentification MVola impossible.');
            }
            return $res->json('access_token');
        });
    }

    private function mvolaHeaders(string $correlationId): array
    {
        $c = $this->mvolaConfig();

        return [
            'Version' => '1.0',
            'X-CorrelationID' => $correlationId,
            'UserLanguage' => 'FR',
            'UserAccountIdentifier' => 'msisdn;' . $c['merchant_msisdn'],
            'partnerName' => $c['partner_name'],
            'Cache-Control' => 'no-cache',
            'X-Callback-URL' => url('/api/payments/callback/mvola/' . config('services.mobile_money.callback_token')),
        ];
    }

    private function chargeMvola(Payment $payment, string $phone): array
    {
        $c = $this->mvolaConfig();
        $correlationId = (string) Str::uuid();

        $res = Http::withToken($this->mvolaToken())
            ->withHeaders($this->mvolaHeaders($correlationId))
            ->post($c['base_url'] . '/mvola/mm/transactions/type/merchantpay/1.0.0/', [
                'amount' => (string) (int) $payment->amount,
                'currency' => 'Ar',
                'descriptionText' => 'Cotisation ' . $payment->for_month,
                'requestDate' => now()->utc()->format('Y-m-d\TH:i:s.v\Z'),
                'requestingOrganisationTransactionReference' => $payment->receipt_number,
                'originalTransactionReference' => $payment->receipt_number,
                'debitParty' => [['key' => 'msisdn', 'value' => $phone]],
                'creditParty' => [['key' => 'msisdn', 'value' => $c['merchant_msisdn']]],
                'metadata' => [['key' => 'partnerName', 'value' => $c['partner_name']]],
            ]);

        if ($res->failed()) {
            throw new \RuntimeException('Demande refusée par MVola : ' . $res->body());
        }

        return [
            'status' => 'en_attente',
            'reference' => (string) $res->json('serverCorrelationId'),
            'redirect_url' => null,
        ];
    }

    private function statusMvola(Payment $payment): string
    {
        if (! $payment->transaction_reference) {
            return 'en_attente';
        }

        $res = Http::withToken($this->mvolaToken())
            ->withHeaders($this->mvolaHeaders((string) Str::uuid()))
            ->get($this->mvolaConfig()['base_url'] . '/mvola/mm/transactions/type/merchantpay/1.0.0/status/' . $payment->transaction_reference);

        if ($res->failed()) {
            return 'en_attente';
        }

        return match (strtolower((string) $res->json('status'))) {
            'completed' => 'valide',
            'failed', 'rejected' => 'annule',
            default => 'en_attente',
        };
    }
}