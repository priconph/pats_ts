<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class ACDCSDrawingNo extends Model
{
    protected $table = 'tbl_active_docs';
    protected $connection = 'mysql_rapid';
}
