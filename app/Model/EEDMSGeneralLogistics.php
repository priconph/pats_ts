<?php

namespace App\Model;
use App\Model\EEDMSTrouble;

use App\Support\LegacyModel as Model;

class EEDMSGeneralLogistics extends Model
{
    protected $table = 'generallogistics';
    protected $connection = 'mysql_rapid_eedms_v2';

}
