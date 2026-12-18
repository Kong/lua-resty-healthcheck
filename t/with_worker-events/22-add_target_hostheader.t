use Test::Nginx::Socket::Lua;
use Cwd qw(cwd);

workers(1);

plan tests => repeat_each() * blocks() * 2;

my $pwd = cwd();

our $HttpConfig = qq{
    lua_package_path "$pwd/lib/?.lua;;";
    lua_shared_dict test_shm 8m;
    lua_shared_dict my_worker_events 8m;
};

run_tests();

__DATA__

=== TEST 1: add_target() updates hostheader on an existing target
--- http_config eval: $::HttpConfig
--- config
    location = /t {
        content_by_lua_block {
            local we = require "resty.worker.events"
            assert(we.configure{ shm = "my_worker_events", interval = 0.1 })
            local healthcheck = require("resty.healthcheck")
            local config = {
                name = "testing",
                shm_name = "test_shm",
                checks = {
                    active = {
                        healthy = {
                            interval = 999, -- we don't want active checks
                        },
                        unhealthy = {
                            interval = 999, -- we don't want active checks
                        }
                    }
                }
            }
            local checker = healthcheck.new(config)

            local function stored_target()
                local raw = ngx.shared.test_shm:get("lua-resty-healthcheck:testing:target_list")
                local ok, buffer = pcall(require, "string.buffer")
                local targets
                if ok and buffer and buffer.decode then
                    targets = buffer.decode(raw)
                else
                    targets = require("cjson.safe").decode(raw)
                end
                return targets[1]
            end

            local ok = checker:add_target("127.0.0.1", 2112, "target.example.test", true, "old.example.test")
            ngx.say(ok)
            ngx.say(stored_target().hostheader)
            ngx.sleep(0.01) -- let the worker event propagate to the local cache
            local status = checker:get_target_status("127.0.0.1", 2112, "target.example.test")
            ngx.say(status)

            ok = checker:add_target("127.0.0.1", 2112, "target.example.test", false, "new.example.test")
            ngx.say(ok)
            ngx.say(stored_target().hostheader)
            ngx.sleep(0.01)
            status = checker:get_target_status("127.0.0.1", 2112, "target.example.test")
            ngx.say(status)

            ok = checker:add_target("127.0.0.1", 2112, "target.example.test", true)
            ngx.say(ok)
            local target = stored_target()
            ngx.say(target.hostheader == nil and "nil" or target.hostheader)
        }
    }
--- request
GET /t
--- response_body
true
old.example.test
true
true
new.example.test
true
true
nil



=== TEST 2: add_target() updates hostheader after delayed_clear()
--- http_config eval: $::HttpConfig
--- config
    location = /t {
        content_by_lua_block {
            local we = require "resty.worker.events"
            assert(we.configure{ shm = "my_worker_events", interval = 0.1 })
            local healthcheck = require("resty.healthcheck")
            local config = {
                name = "testing",
                shm_name = "test_shm",
                checks = {
                    active = {
                        healthy = {
                            interval = 999, -- we don't want active checks
                        },
                        unhealthy = {
                            interval = 999, -- we don't want active checks
                        }
                    }
                }
            }

            local function stored_target()
                local raw = ngx.shared.test_shm:get("lua-resty-healthcheck:testing:target_list")
                local ok, buffer = pcall(require, "string.buffer")
                local targets
                if ok and buffer and buffer.decode then
                    targets = buffer.decode(raw)
                else
                    targets = require("cjson.safe").decode(raw)
                end
                return targets[1]
            end

            local checker1 = healthcheck.new(config)
            local ok = checker1:add_target("127.0.0.1", 2113, "target.example.test", false, "old.example.test")
            ngx.say(ok)
            checker1:delayed_clear(1)
            ngx.say(stored_target().purge_time ~= nil)

            local checker2 = healthcheck.new(config)
            ok = checker2:add_target("127.0.0.1", 2113, "target.example.test", true, "new.example.test")
            ngx.say(ok)
            local target = stored_target()
            ngx.say(target.hostheader)
            ngx.say(target.purge_time == nil)
            local status = checker2:get_target_status("127.0.0.1", 2113, "target.example.test")
            ngx.say(status)

            checker2:delayed_clear(1)
            ok = checker2:add_target("127.0.0.1", 2113, "target.example.test", true)
            ngx.say(ok)
            target = stored_target()
            ngx.say(target.hostheader == nil and "nil" or target.hostheader)
        }
    }
--- request
GET /t
--- response_body
true
true
true
new.example.test
true
false
true
nil
