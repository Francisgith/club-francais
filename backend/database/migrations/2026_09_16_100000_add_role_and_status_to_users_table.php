<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('role')->default('member')->after('email'); // 'admin' ou 'member'
            $table->string('status')->default('pending_verification')->after('role'); // 'pending_verification', 'pending_approval', 'active', 'rejected'
            $table->string('verification_code', 10)->nullable()->after('status');
            $table->string('phone')->nullable()->after('verification_code');
            $table->unsignedBigInteger('member_id')->nullable()->after('phone');
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn(['role', 'status', 'verification_code', 'phone', 'member_id']);
        });
    }
};
