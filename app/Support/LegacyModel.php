<?php

namespace App\Support;

use DateTimeInterface;
use Illuminate\Database\Eloquent\Model;

/**
 * Laravel 7 serializes dates in JSON as ISO-8601 UTC.
 * Keep the pre-7 "Y-m-d H:i:s" format so existing Vue/DataTables code keeps working.
 */
class LegacyModel extends Model
{
    protected function serializeDate(DateTimeInterface $date)
    {
        return $date->format('Y-m-d H:i:s');
    }
}
