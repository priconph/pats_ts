<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class RequestSummary extends Model
{
    protected $table = 'tbl_request_summary';
    protected $connection = 'mysql_subsystem';
}
