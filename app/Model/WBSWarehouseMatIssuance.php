<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class WBSWarehouseMatIssuance extends Model
{
    protected $table = 'tbl_wbs_warehouse_mat_issuance';
    protected $connection = 'mysql_subsystem';
}
