# setup:
# 	@make build
# 	@make up
# 	@make composer-update
# ps:
# 	docker-compose ps
# build:
# 	docker-compose build --no-cache --force-rm
# fresh:
# 	@make stop
# 	@make up
# stop:
# 	docker-compose stop
# up:
# 	docker-compose up -d
# composer-update:
# 	docker exec laravel-vue bash -c "composer update"
# data:
# 	docker exec laravel-vue bash -c "php artisan migrate"
# 	docker exec laravel-vue bash -c "php artisan db:seed" pats_ts-app-1
clear:
	php artisan config:cache
	php artisan config:clear
	php artisan cache:clear
	php artisan route:clear
	php artisan view:clear
setup:
	@make build
	@make up
build:
    sudo docker compose -f docker-compose.yml build --no-cache --force-rm
ps:
	sudo docker compose -f docker-compose.yml ps
fresh:
	@make stop
	@make up
stop:
    sudo docker compose -f docker-compose.yml stop
up:
	sudo docker compose -f docker-compose.yml up -d
composer-update:
    sudo docker compose -f docker-compose.yml exec app bash
    sudo docker compose -f docker-compose.yml exec app bash #docker
	docker exec laravel-app bash -c "composer update"
    bash upgrade-laravel.sh 9
data:
	docker exec laravel-app bash -c "php artisan migrate"
	docker exec laravel-app bash -c "php artisan db:seed"
cache:
	docker exec laravel-app bash -c "php artisan config:cache"
	docker exec laravel-app bash -c "php artisan config:clear"
	docker exec laravel-app bash -c "php artisan cache:clear"
