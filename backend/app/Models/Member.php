<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Member extends Model
{
    use HasFactory;

    protected $fillable = [
        'first_name',
        'last_name',
        'email',
        'phone',
        'category',
        'monthly_fee',
        'joined_date',
        'status',
        'address',
        'photo_url',
        'notes',
    ];

    protected $casts = [
        'monthly_fee' => 'decimal:2',
        'joined_date' => 'date',
    ];

    protected $appends = [
        'full_name',
        'current_month_status',
    ];

    public function getFullNameAttribute(): string
    {
        return "{$this->first_name} {$this->last_name}";
    }

    public function payments(): HasMany
    {
        return $this->hasMany(Payment::class)->orderBy('payment_date', 'desc');
    }

    public function user()
    {
        return $this->hasOne(User::class);
    }

    /**
     * Obtenir le statut de paiement pour un mois donné (ex: '2026-09')
     */
    public function getCurrentMonthStatusAttribute(): array
    {
        $currentMonth = now()->format('Y-m');
        $payment = $this->payments()->where('for_month', $currentMonth)->where('status', 'valide')->first();

        if ($payment) {
            return [
                'paid' => true,
                'status' => 'paye',
                'label' => 'À jour',
                'amount_paid' => (float) $payment->amount,
                'payment_id' => $payment->id,
                'date' => $payment->payment_date,
            ];
        }

        return [
            'paid' => false,
            'status' => 'impaye',
            'label' => 'Cotisation due',
            'amount_due' => (float) $this->monthly_fee,
            'month' => $currentMonth,
        ];
    }
}
