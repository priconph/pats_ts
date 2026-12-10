<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class RequestDetail extends Model
{
    protected $table = 'tbl_request_detail';
    protected $connection = 'mysql_subsystem';
}
