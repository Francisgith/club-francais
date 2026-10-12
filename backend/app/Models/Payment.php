<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Payment extends Model
{
    use HasFactory;

    protected $fillable = [
        'member_id',
        'amount',
        'for_month',
        'payment_date',
        'payment_method',
        'payment_operator',
        'transaction_reference',
        'receipt_number',
        'status',
        'notes',
        'recorded_by',
    ];

    protected $casts = [
        'amount' => 'decimal:2',
        'payment_date' => 'date',
    ];

    protected static function booted(): void
    {
        static::creating(function ($payment) {
            if (empty($payment->receipt_number)) {
                $month = str_replace('-', '', $payment->for_month ?? now()->format('Ym'));
                $random = strtoupper(substr(uniqid(), -4));
                $payment->receipt_number = "REC-{$month}-{$random}";
            }
        });
    }

    public function member(): BelongsTo
    {
        return $this->belongsTo(Member::class);
    }

    public function recordedBy(): BelongsTo
    {
        return $this->belongsTo(User::class, 'recorded_by');
    }
}
